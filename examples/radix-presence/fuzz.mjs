// Random orders of toggles, new keys, browser events and animation ends against the real
// @radix-ui/react-presence 1.1.17, with a small stand-in for the browser's animation engine, to check what
// Presence.tla assumes (the model's abstractions: one node, one animation, events in order).
// At rest (every event delivered, every animation ended) the content must be on the screen exactly when
// `present` is true: the model's GoneAfterExit and ShownWhileOpen.
// Usage: node fuzz.mjs [runs] [steps] [seed]   (npm run react:18 | react:19 first)
import { JSDOM } from 'jsdom';

const runs = Number(process.argv[2] ?? 300), steps = Number(process.argv[3] ?? 10);
let seed = Number(process.argv[4] ?? 1);
const rand = (n) => { seed = (seed * 1664525 + 1013904223) >>> 0; return seed % n; };

const { window } = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true });
const computed = window.getComputedStyle.bind(window);
window.getComputedStyle = (node, pseudo) => new Proxy({}, { get: (_, prop) => computed(node, pseudo)[prop] });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node,
  getComputedStyle: window.getComputedStyle, CSS: { escape: (s) => String(s) },
});
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { Presence } = await import('@radix-ui/react-presence');
const { createElement: h, act, StrictMode } = React;
console.error = () => {};
const style = document.createElement('style');
style.textContent = '[data-state=open]{animation-name:fade}[data-state=closed]{animation-name:hide}';
document.head.appendChild(style);

const name = (ds) => (ds === 'open' ? 'fade' : 'hide');
let failures = 0;
for (const strict of [false, true]) {
  for (let r = 0; r < runs; r++) {
    const container = document.createElement('div');
    document.body.appendChild(container);
    const root = createRoot(container);
    let setOpen, setKey, open = true, key = 0;
    const App = () => {
      const [o, so] = React.useState(true);
      const [k, sk] = React.useState(0);
      setOpen = so; setKey = sk;
      return h(Presence, { present: o }, h('div', { id: 'content', key: k, 'data-state': o ? 'open' : 'closed' }));
    };
    await act(() => root.render(strict ? h(StrictMode, null, h(App)) : h(App)));

    // The browser: the node it knows, its running animation, and the events it will dispatch, in order.
    let known = null, knownDs = null, run = null;
    const queue = [], log = [];
    const sync = () => {
      const node = document.querySelector('#content');
      if (!node) { known = null; run = null; return; }
      const ds = node.getAttribute('data-state');
      if (node !== known) { known = node; knownDs = null; run = null; }
      if (ds === knownDs) return;
      if (run) queue.push({ kind: 'animationcancel', node, name: run });
      knownDs = ds; run = name(ds);
      queue.push({ kind: 'animationstart', node, name: run });
    };
    const dispatch = async (ev) => act(() => {
      const e = new window.Event(ev.kind, { bubbles: true });
      Object.defineProperty(e, 'animationName', { value: ev.name });
      ev.node.dispatchEvent(e);
    });
    const step = async (move) => {
      log.push(move);
      if (move === 'toggle') { open = !open; await act(() => setOpen(open)); }
      else if (move === 'rekey') { key ^= 1; await act(() => setKey(key)); }
      else if (move === 'deliver' && queue.length) await dispatch(queue.shift());
      else if (move === 'finish' && run && !queue.length) { queue.push({ kind: 'animationend', node: known, name: run }); run = null; }
      sync();
    };
    sync();
    for (let i = 0; i < steps; i++) await step(['toggle', 'rekey', 'deliver', 'deliver', 'finish'][rand(5)]);
    while (queue.length || run) { await step(queue.length ? 'deliver' : 'finish'); }
    await act(async () => {});
    const present = !!document.querySelector('#content');
    if (present !== open) {
      failures++;
      if (failures <= 5) console.log(`strict=${strict} run ${r}: present=${open} but content ${present ? 'shown' : 'gone'}: ${log.join(' ')}`);
    }
    await act(() => root.unmount());
    container.remove();
  }
}
console.log(`react ${React.version}: ${runs * 2} runs of ${steps} random steps (StrictMode off and on), ${failures} at rest in the wrong state`);
process.exit(failures ? 1 : 0);

// Real-React repros for the bugs in docs/bugs-found/radix-presence.md.
// @radix-ui/react-presence 1.1.17 from npm, React from node_modules (npm run react:18 | react:19), jsdom.
// The bug tests fail on purpose: each asserts what should happen. The controls pass.
//
// jsdom has no animation engine. Its getComputedStyle does read animation-name from a style sheet,
// so Presence sees the same names a browser gives it, and the test dispatches the events the browser
// would: animationstart, animationcancel and animationend, with an `animationName`.
// A browser's getComputedStyle returns a live object, which Presence keeps and reads later; jsdom's
// returns a copy. The wrapper below makes jsdom's live: it computes again at each read.
// jsdom has no CSS.escape; the names here have no character that it would escape.
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true });
const computed = window.getComputedStyle.bind(window);
window.getComputedStyle = (node, pseudo) => new Proxy({}, { get: (_, prop) => computed(node, pseudo)[prop] });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node,
  getComputedStyle: window.getComputedStyle,
  CSS: { escape: (s) => String(s) },
});
const React = await import('react');
const { createRoot } = await import('react-dom/client');
// PATCHED=1 runs the same tests on a copy of the installed package (written next to it, not committed)
// with the change of the write-up: whole names, and no animation of that name still running.
let entry = '@radix-ui/react-presence';
if (process.env.PATCHED) {
  const dist = createRequire(import.meta.url).resolve(entry).replace(/index\.js$/, 'index.mjs');
  const source = readFileSync(dist, 'utf8');
  const old = 'currentAnimationName.includes(CSS.escape(event.animationName))';
  assert.ok(source.includes(old), 'the line to change is there');
  const changed = 'currentAnimationName.split(", ").includes(CSS.escape(event.animationName)) && !(node.getAnimations?.() ?? []).some((a) => a.animationName === event.animationName && a.playState !== "finished")';
  const patched = dist.replace(/index\.mjs$/, 'index.patched.mjs');
  writeFileSync(patched, source.replace(old, changed));
  entry = pathToFileURL(patched).href;
}
const { Presence } = await import(entry);
const { createElement: h, act, StrictMode } = React;
console.log('react', React.version, '@radix-ui/react-presence 1.1.17', process.env.PATCHED ? 'PATCHED' : '');

const origError = console.error;
console.error = (...a) => { if (!/not wrapped in act/.test(String(a[0]))) origError(...a); };

// The CSS of a dialog: an animation for each data-state. `exit` is the name of the closed one.
const css = (enter, exit) => `[data-state=open]{animation-name:${enter}}[data-state=closed]{animation-name:${exit}}`;
const style = document.createElement('style');
document.head.appendChild(style);

// What node.getAnimations() would say: the tests name the animations that run.
let running = [];
window.Element.prototype.getAnimations = () => running.map((animationName) => ({ animationName, playState: 'running' }));

const $ = (sel) => document.querySelector(sel);
const anim = (kind, target, animationName) => act(() => {
  const e = new window.Event(kind, { bubbles: true });
  Object.defineProperty(e, 'animationName', { value: animationName });
  target.dispatchEvent(e);
});

for (const strict of [false, true]) {
  const tag = `strict=${strict}`;
  let root, container, setOpen, setKey;
  const mount = async ({ enter, exit, open = true }) => {
    style.textContent = css(enter, exit);
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    const App = () => {
      const [o, so] = React.useState(open);
      const [k, sk] = React.useState(0);
      setOpen = so; setKey = sk;
      return h(Presence, { present: o },
        h('div', { id: 'content', key: k, 'data-state': o ? 'open' : 'closed' }, 'content'));
    };
    await act(() => root.render(strict ? h(StrictMode, null, h(App)) : h(App)));
  };
  const unmount = async () => { running = []; await act(() => root.unmount()); container.remove(); };

  // Controls: what the model says holds (Presence.tla, the settled invariants) and the real code does.
  test(`${tag}: control: an exit animation ends, the content is removed`, async () => {
    await mount({ enter: 'fade', exit: 'hide' });
    const content = $('#content');
    await anim('animationstart', content, 'fade');
    await anim('animationend', content, 'fade');
    await act(() => setOpen(false));
    await anim('animationstart', content, 'hide');
    assert.ok($('#content'));
    await anim('animationend', content, 'hide');
    assert.equal($('#content'), null);
    await act(() => setOpen(true));                           // and opens again
    assert.ok($('#content'));
    await unmount();
  });

  test(`${tag}: control: a new node during the exit animation ends it with its own animationend`, async () => {
    await mount({ enter: 'fade', exit: 'hide' });
    const first = $('#content');
    await act(() => setOpen(false));
    await anim('animationstart', first, 'hide');
    await act(() => setKey(1));                               // Presence keeps rendering the child: a new node
    const second = $('#content');
    assert.notEqual(first, second);
    await anim('animationend', first, 'hide');                // the old node has no listeners left
    assert.ok($('#content'));
    await anim('animationend', second, 'hide');
    assert.equal($('#content'), null);
    await unmount();
  });

  test(`${tag}: control: unmounting during the exit animation removes the listeners`, async () => {
    await mount({ enter: 'fade', exit: 'hide' });
    const content = $('#content');
    const remove = content.removeEventListener.bind(content);
    // Presence added its listeners when the node mounted; count what is removed from now on.
    await act(() => setOpen(false));
    let removed = 0;
    content.removeEventListener = (t, ...r) => { removed++; return remove(t, ...r); };
    await unmount();
    assert.equal(removed, 3, 'animationstart, animationcancel and animationend are removed');
  });

  // Bug 1, Presence.tla (ExitNotCut, with Prefix = TRUE): handleAnimationEnd compares names with
  // String.includes, so the animationcancel of the enter animation "fade", which a browser sends
  // after the close, ends the exit animation "fadeOut" whose name contains "fade".
  for (const [exit, ctl] of [['hide', 'control: exit name "hide" does not contain "fade"'], ['fadeOut', 'exit name "fadeOut" contains "fade"']]) {
    test(`${tag}: close during the enter animation, ${ctl}`, async () => {
      await mount({ enter: 'fade', exit });
      const content = $('#content');
      await anim('animationstart', content, 'fade');          // the enter animation runs
      await act(() => setOpen(false));                        // the user closes it: data-state closed
      assert.ok($('#content'), 'kept for the exit animation');
      running = [exit];                                       // the exit animation runs from now on
      await anim('animationcancel', content, 'fade');         // the browser cancels the enter animation
      await anim('animationstart', content, exit);            // and starts the exit animation
      assert.ok($('#content'), 'the exit animation is still running: the content must stay');
      running = [];
      await anim('animationend', content, exit);              // the exit animation ends
      assert.equal($('#content'), null, 'unmounted after the exit animation');
      await unmount();
    });
  }

  // Bug 2, Presence.tla (ExitNotCut, Prefix = FALSE, three toggles): the browser sends the events of
  // several style changes in one frame, and the handler reads the style as it is then. After
  // close, reopen, close, the animationcancel of the first exit animation ("hide") comes while the
  // second one, also "hide", runs, and it passes for the current animation.
  for (const [events, ctl] of [[false, 'control: only the second exit animation reports'], [true, 'events of the first exit animation arrive late']]) {
    test(`${tag}: close, reopen, close within a frame, ${ctl}`, async () => {
      await mount({ enter: 'fade', exit: 'hide' });
      const content = $('#content');
      await anim('animationstart', content, 'fade');
      await act(() => setOpen(false));                        // close: exit animation 1
      await act(() => setOpen(true));                         // reopen before a frame: it is cancelled
      await act(() => setOpen(false));                        // close: exit animation 2
      running = ['hide'];
      assert.ok($('#content'));
      if (events) {                                           // the browser reports all three style changes
        await anim('animationcancel', content, 'fade');
        await anim('animationstart', content, 'hide');
        await anim('animationcancel', content, 'hide');       // exit animation 1 was cancelled by the reopen
      } else {
        await anim('animationcancel', content, 'fade');
      }
      await anim('animationstart', content, 'hide');
      assert.ok($('#content'), 'exit animation 2 is still running: the content must stay');
      running = [];
      await anim('animationend', content, 'hide');
      assert.equal($('#content'), null, 'unmounted after exit animation 2');
      await unmount();
    });
  }
}

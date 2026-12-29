// usage: node repro.mjs SCENARIO toaster|headless [strict]
// Runs one scenario against react-hot-toast built from commit e725d38.
import { JSDOM } from 'jsdom';
import FakeTimers from '@sinonjs/fake-timers';

const dom = new JSDOM('<!doctype html><div id="root"></div>', { pretendToBeVisual: true });
for (const k of ['window', 'document', 'navigator', 'MutationObserver', 'HTMLElement', 'Node'])
  Object.defineProperty(globalThis, k, { value: k === 'window' ? dom.window : dom.window[k], configurable: true });
globalThis.matchMedia = dom.window.matchMedia = () => ({ matches: false });
globalThis.IS_REACT_ACT_ENVIRONMENT = true;
const clock = FakeTimers.install({ now: 1_000_000, toFake: ['Date', 'setTimeout', 'clearTimeout'] });

const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { flushSync } = await import('react-dom');
const lib = await import('./build/index.mjs');
const h = React.createElement;
const [scenario, renderer = 'toaster', mode] = process.argv.slice(2);
const toast = lib.toast;

function Headless({ toasterId }) {
  const { toasts, handlers } = lib.useToaster(undefined, toasterId);
  return h('div', { id: 'box', onMouseEnter: handlers.startPause, onMouseLeave: handlers.endPause },
    toasts.map((t) => h('p', { key: t.id }, t.icon ? `[${t.icon}] ` : '', `${t.visible ? '' : '(hidden) '}${t.message}`)));
}
const Toaster = ({ toasterId }) =>
  renderer === 'headless'
    ? h(Headless, { toasterId })
    : h(lib.Toaster, { toasterId },
        (t) => h('p', null, t.icon ? `[${t.icon}] ` : '', `${t.visible ? '' : '(hidden) '}${t.message}`));

let error = null;
const root = createRoot(document.getElementById('root'), {
  onUncaughtError: (e) => { error = e; },
  onCaughtError: (e) => { error = e; },
});
const act = async (f) => { await React.act(async () => { f && f(); }); };
const render = (el) => act(() => root.render(mode === 'strict' ? h(React.StrictMode, null, el) : el));
const wait = (ms) => act(() => clock.tick(ms));
const shown = () => [...document.querySelectorAll('p')].map((p) => p.textContent);
const log = (label) => console.log(`  ${label}: ${JSON.stringify(shown())}`);

async function lateRemove(flushFirst) {
  await render(h(Toaster));
  await act(() => toast('Saved', { id: 'save' }));
  await act(() => toast.dismiss('save'));
  await wait(999);
  // The same id again, from code outside an event handler, 1 ms before the
  // remove timer. act() would flush the effect first and hide the window.
  globalThis.IS_REACT_ACT_ENVIRONMENT = false;
  toast('Saved again', { id: 'save' });
  if (flushFirst)
    for (let i = 0; i < 200; i++) await new Promise((r) => setImmediate(r));
  log('before the old timer');
  clock.tick(1);
  globalThis.IS_REACT_ACT_ENVIRONMENT = true;
  await act();
  await new Promise((r) => setImmediate(r));
  await wait(100);
  log('100 ms after the old timer, of a 4000 ms duration');
}

const scenarios = {
  async 'switch-stale'() {
    await render(h(Toaster, { toasterId: 'a' }));
    await act(() => toast.loading('toast for a', { toasterId: 'a' }));
    log('toasterId a');
    await render(h(Toaster, { toasterId: 'b' }));
    log('toasterId b, which has no toasts');
  },
  async 'switch-crash'() {
    // Toaster a had a toast before, and has none when the component mounts.
    if (renderer === 'headless') toast.loading('toast for a', { toasterId: 'a' });
    else {
      toast('old', { id: 'old', toasterId: 'a' });
      toast.remove('old', 'a');
    }
    await render(h(Toaster, { toasterId: 'a' }));
    log('toasterId a');
    try { await render(h(Toaster, { toasterId: 'b' })); } catch (e) { error = e; }
    console.log(`  toasterId b, never used: ${error ? 'threw ' + error.message : 'no error'}`);
  },
  async 'switch-removes'() {
    await render(h(Toaster, { toasterId: 'a' }));
    await render(h(Toaster, { toasterId: 'b' }));
    await act(() => toast('saved', { id: 's', toasterId: 'b' }));
    await act(() => toast.dismiss('s', 'b'));
    log('dismissed');
    await wait(60_000);
    log('60 s later');
  },
  async remount() {
    await render(h(Toaster));
    await act(() => toast('Copied', { id: 'clipboard' }));
    await act(() => toast.dismiss('clipboard'));
    await wait(100);
    await render(null);
    await wait(100);
    await render(h(Toaster));
    await act(() => toast('Copied', { id: 'clipboard' }));
    log('shown again, 200 ms after the dismiss');
    await wait(900);
    log('900 ms later, of a 4000 ms duration');
  },
  async 'late-remove'() { await lateRemove(false); },
  // The control: the same, but React renders and runs its effects first.
  async 'late-remove-control'() { await lateRemove(true); },
  async pause() {
    await render(h(Toaster));
    await act(() => toast('first', { id: '1' }));
    const box = () => document.querySelector('p').parentElement;
    const over = (type) => act(() =>
      box().dispatchEvent(new window.MouseEvent(type, { bubbles: true })));
    await over('mouseover');
    await wait(10_000);
    await act(() => toast('second', { id: '2' }));
    await wait(100);
    await over('mouseout');
    await wait(4_100);
    log('4.1 s after the pointer left; "second" waited 0.1 s paused, duration 4 s');
    await wait(10_000);
    log('14.1 s after');
  },
  async 'promise-icon'() {
    let resolve;
    const p = new Promise((r) => { resolve = r; });
    await render(h(Toaster));
    await act(() => toast.promise(p, { loading: 'Saving', success: 'Saved' }, { loading: { icon: 'hourglass' } }));
    log('pending');
    await act(async () => { resolve(); await p; });
    log('resolved');
  },
};

console.log(`${scenario} ${renderer} React ${React.version}${mode ? ' StrictMode' : ''}`);
console.error = () => {};     // React 18 prints the stack of a render error
window.addEventListener('error', (e) => e.preventDefault());
await scenarios[scenario]();
process.exit(0);

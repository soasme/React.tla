// Replays the counterexamples of ../Notistack.tla on the published notistack 3.0.2
// and real React, in jsdom. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test repro.test.mjs
//
// A test fails when notistack breaks its invariant. The last tests are controls:
// behaviour the model says holds. Time is real: enter and exit transitions are
// 20 ms (80 ms to enter where a test needs a longer window), and notistack's own
// Collapse adds 125 + 175 ms before a closed snackbar leaves the provider's state.
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');
const dom = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/', pretendToBeVisual: true });
const { window } = dom;
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: false });
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
Object.assign(globalThis, { HTMLElement: window.HTMLElement });

const React = require('react');
const { createRoot } = require('react-dom/client');
const notistack = require('notistack');
const { SnackbarProvider, useSnackbar } = notistack;
const h = React.createElement;
import { readFileSync } from 'node:fs';
console.log(`react ${React.version}, notistack ${JSON.parse(readFileSync(dir + '/node_modules/notistack/package.json')).version}`);

const strict = process.env.STRICT === '1';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (fn, ms = 3000) => {
  for (let t = 0; t < ms; t += 5) {
    if (fn()) return true;
    await sleep(5);
  }
  return false;
};

// Errors that a callback of notistack throws inside React reach the window.
const errors = [];
window.addEventListener('error', (e) => { e.preventDefault(); errors.push(e.error?.message ?? e.message); });
const origConsoleError = console.error;
console.error = (...a) => {   // React's duplicate-key warning is expected in the tests that reuse a key
  if (!/same key|uncaught|error boundar|An error occurred/i.test(String(a[0]))) origConsoleError(...a);
};

// Each test gets a fresh provider; the app calls the context's functions, as `app`.
async function withProvider(props, body) {
  const app = {};
  function Grab() { Object.assign(app, useSnackbar()); return null; }
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  const tree = h(SnackbarProvider, { transitionDuration: { enter: 20, exit: 20 }, autoHideDuration: null, ...props }, h(Grab));
  root.render(strict ? h(React.StrictMode, null, tree) : tree);
  await sleep(30);
  errors.length = 0;
  const view = {
    app, root,
    shown: () => [...document.querySelectorAll('.notistack-Snackbar')].map((e) => e.textContent),
    el: () => document.querySelector('.notistack-Snackbar'),
    unmount: () => root.unmount(),
  };
  try {
    await body(view);
  } finally {
    try { root.unmount(); } catch {}
    container.remove();
    await sleep(30);
  }
}
const mouse = (el, type, related = null) =>
  el.dispatchEvent(new window.MouseEvent(type, { bubbles: true, relatedTarget: related }));
const hover = (el) => mouse(el, 'mouseover');
const unhover = (el) => mouse(el, 'mouseout', document.body);
const blur = () => window.dispatchEvent(new window.Event('blur'));
const focus = () => window.dispatchEvent(new window.Event('focus'));

// ---- the bugs ---------------------------------------------------------------

test('bug 1a key reused while the first snack exits: the new snack is removed with it (NoLostSnack)', async () => {
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('first', { key: 'a' });
    await until(() => shown().includes('first'));
    await sleep(60);                                   // entered
    app.closeSnackbar('a');
    await sleep(5);
    app.enqueueSnackbar('second', { key: 'a' });       // the first is still leaving
    await sleep(1200);                                 // its exit finishes at about 320 ms
    assert.deepEqual(shown(), ['second']);
  });
});

test('bug 1b key reused while the first snack waits to enter, maxSnack 1: the queued snack is dropped (NoLostSnack)', async () => {
  await withProvider({ maxSnack: 1 }, async ({ app, shown }) => {
    app.enqueueSnackbar('first', { key: 'a' });
    app.enqueueSnackbar('second', { key: 'a' });       // queued; the first is asked to close
    await sleep(1200);
    assert.deepEqual(shown(), ['second']);
  });
});

test('bug 2 preventDuplicate with a key: an enqueue is dropped for a snack that is closing (NoDropForClosing)', async () => {
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('first', { key: 'a' });
    await until(() => shown().includes('first'));
    await sleep(60);
    app.closeSnackbar('a');
    await sleep(5);
    app.enqueueSnackbar('second', { key: 'a', preventDuplicate: true });
    await sleep(1200);
    assert.deepEqual(shown(), ['second']);
  });
});

test('bug 3 key 0: onEntered and onExited get no key and throw (NoThrow)', async () => {
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('zero', { key: 0 });
    await sleep(300);
    assert.deepEqual(errors, []);
    assert.deepEqual(shown(), ['zero']);
  });
});

test('bug 4a closeSnackbar before the snack has entered: onClose runs twice (OneCloseCall)', async () => {
  const calls = [];
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('x', { key: 'k', transitionDuration: { enter: 150, exit: 20 }, onClose: (e, reason) => calls.push(reason) });
    await until(() => shown().includes('x'));
    app.closeSnackbar('k');                            // the Slide is still entering
    await sleep(1000);
    assert.deepEqual(calls, ['instructed']);
  });
});

test('bug 4c closeSnackbar before the snack has entered: its autoHide timer still fires onClose (OneCloseCall)', async () => {
  const calls = [];
  await withProvider({ autoHideDuration: 100 }, async ({ app, shown }) => {
    app.enqueueSnackbar('x', { key: 'k', transitionDuration: { enter: 150, exit: 20 }, onClose: (e, reason) => calls.push(reason) });
    await until(() => shown().includes('x'));
    await sleep(10);
    app.closeSnackbar('k');                            // the timer is still running
    await sleep(1000);
    assert.deepEqual(calls, ['instructed']);
  });
});

test('bug 4b the pointer leaves a snack that is closing: onClose runs again, with "timeout" (OneCloseCall)', async () => {
  const calls = [];
  await withProvider({ autoHideDuration: 100 }, async ({ app, shown, el }) => {
    app.enqueueSnackbar('x', { key: 'k', onClose: (e, reason) => calls.push(reason) });
    await until(() => shown().includes('x'));
    await sleep(50);
    const node = el();
    hover(node);
    await sleep(10);
    app.closeSnackbar('k');                            // closing, the pointer still over it
    await sleep(5);
    unhover(node);                                     // handleResume restarts the timer
    await sleep(1000);
    assert.deepEqual(calls, ['instructed']);
  });
});

test('bug 5 closeSnackbar() with no key leaves the queue: a queued snack appears afterwards (CloseAllEmptiesQueue)', async () => {
  await withProvider({ maxSnack: 1 }, async ({ app, shown }) => {
    app.enqueueSnackbar('a', { key: 'a' });
    await until(() => shown().includes('a'));
    await sleep(60);
    app.enqueueSnackbar('b', { key: 'b' });
    app.enqueueSnackbar('c', { key: 'c' });
    await sleep(5);
    app.closeSnackbar();                               // the app closes everything
    await sleep(2000);
    assert.deepEqual(shown(), []);
  });
});

test('bug 6a the window regains focus while the pointer is over a snack: its timer restarts (TimerFollowsUser)', async () => {
  await withProvider({ autoHideDuration: 150 }, async ({ app, shown, el }) => {
    app.enqueueSnackbar('x', { key: 'k' });
    await until(() => shown().includes('x'));
    const node = el();
    hover(node);
    await sleep(10);
    blur();
    focus();                                           // handleResume, the pointer is still there
    await sleep(900);
    assert.deepEqual(shown(), ['x']);
  });
});

test('bug 6b the pointer leaves while the window is blurred: the timer restarts (TimerFollowsUser)', async () => {
  await withProvider({ autoHideDuration: 150 }, async ({ app, shown, el }) => {
    app.enqueueSnackbar('x', { key: 'k' });
    await until(() => shown().includes('x'));
    const node = el();
    hover(node);
    await sleep(10);
    blur();
    unhover(node);                                     // handleResume, the window has no focus
    await sleep(900);
    assert.deepEqual(shown(), ['x']);
  });
});

test('bug 6c a snack enqueued while the window is blurred closes by its timer (TimerFollowsUser; upstream #282, closed)', async () => {
  await withProvider({ autoHideDuration: 150 }, async ({ app, shown }) => {
    blur();
    app.enqueueSnackbar('x', { key: 'k' });            // the timer starts: no blur event follows
    await sleep(900);
    assert.deepEqual(shown(), ['x']);
    focus();
  });
});

test('bug 7 closeSnackbar after the provider unmounted still calls onClose (NoCallbackAfterUnmount)', async () => {
  const calls = [];
  await withProvider({ onClose: (e, reason) => calls.push(['provider', reason]) }, async ({ app, shown, unmount }) => {
    app.enqueueSnackbar('x', { key: 'k', onClose: (e, reason) => calls.push(['snack', reason]) });
    await until(() => shown().includes('x'));
    await sleep(60);
    unmount();
    await sleep(20);
    app.closeSnackbar('k');
    await sleep(50);
    assert.deepEqual(calls, []);
  });
});

test('bug 8 maxSnack closes the oldest inside an updater: onClose runs twice under <StrictMode> only (found by reading)', async () => {
  const calls = [];
  await withProvider({ maxSnack: 1, onClose: (e, reason, key) => calls.push([reason, key]) }, async ({ app, shown }) => {
    app.enqueueSnackbar('x', { key: 'k1' });
    await until(() => shown().includes('x'));
    await sleep(60);
    app.enqueueSnackbar('y', { key: 'k2' });
    await sleep(600);
    assert.deepEqual(calls, [['maxsnack', 'k1']]);
  });
});

// ---- controls: behaviour the model says holds --------------------------------

test('control: a new key while another snack exits keeps both lifecycles apart', async () => {
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('first', { key: 'a' });
    await until(() => shown().includes('first'));
    await sleep(60);
    app.closeSnackbar('a');
    await sleep(5);
    app.enqueueSnackbar('second', { key: 'b' });
    await sleep(1200);
    assert.deepEqual(shown(), ['second']);
  });
});

test('control: preventDuplicate drops a duplicate of a snack that stays', async () => {
  await withProvider({}, async ({ app, shown }) => {
    app.enqueueSnackbar('first', { key: 'a' });
    await until(() => shown().includes('first'));
    app.enqueueSnackbar('second', { key: 'a', preventDuplicate: true });
    await sleep(300);
    assert.deepEqual(shown(), ['first']);
  });
});

test('control: autoHideDuration closes a snack and removes it; onClose runs once', async () => {
  const calls = [];
  await withProvider({ autoHideDuration: 80 }, async ({ app, shown }) => {
    app.enqueueSnackbar('x', { key: 'k', onClose: (e, reason) => calls.push(reason) });
    await until(() => shown().includes('x'));
    await sleep(900);
    assert.deepEqual(shown(), []);
    assert.deepEqual(calls, ['timeout']);
  });
});

test('control: hovering, or a blurred window, keeps a snack; leaving or focusing back later closes it', async () => {
  await withProvider({ autoHideDuration: 100 }, async ({ app, shown, el }) => {
    app.enqueueSnackbar('x', { key: 'k' });
    await until(() => shown().includes('x'));
    const node = el();
    hover(node);
    await sleep(10);
    await sleep(500);
    assert.deepEqual(shown(), ['x'], 'hovered');
    unhover(node);
    await sleep(900);
    assert.deepEqual(shown(), [], 'left');
  });
  await withProvider({ autoHideDuration: 100 }, async ({ app, shown }) => {
    app.enqueueSnackbar('x', { key: 'k' });
    await until(() => shown().includes('x'));
    blur();
    await sleep(500);
    assert.deepEqual(shown(), ['x'], 'blurred');
    focus();
    await sleep(900);
    assert.deepEqual(shown(), [], 'focused');
  });
});

test('control: closeSnackbar(key) closes a queued snack with that key, and the others stay', async () => {
  await withProvider({ maxSnack: 1 }, async ({ app, shown }) => {
    app.enqueueSnackbar('a', { key: 'a' });
    await until(() => shown().includes('a'));
    await sleep(60);
    app.enqueueSnackbar('b', { key: 'b' });
    app.enqueueSnackbar('c', { key: 'c' });
    await sleep(5);
    app.closeSnackbar('b');
    await sleep(2000);
    assert.deepEqual(shown(), ['c']);
  });
});

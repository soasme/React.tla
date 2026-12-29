// Real-React repros for the bugs in docs/bugs-found/motion-animatepresence.md.
// framer-motion 15.0.3 from npm (the v15.0.3 tag), React from node_modules (npm run react:18 | react:19).
// The bug tests fail on purpose: each asserts what should happen. The controls pass.
// A child's exit "animation" is a timer that the test fires by hand (`fire`), so the order is exact.
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node,
  getComputedStyle: window.getComputedStyle.bind(window),
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
});
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { AnimatePresence, usePresence } = await import('framer-motion');
const { createElement: h, act, StrictMode, useState, useEffect, useLayoutEffect } = React;
console.log('react', React.version, 'framer-motion 15.0.3');

const origError = console.error;
console.error = (...a) => { if (!/not wrapped in act/.test(String(a[0]))) origError(...a); };

// The timers of the exit animations. `later` is setTimeout; `fire(name)` runs one by hand.
let timers = [];
const later = (name, fn) => { const t = { name, fn, live: true }; timers.push(t); return t; };
const clear = (t) => { t.live = false; };
const fire = (name) => act(async () => {
  const t = timers.find((x) => x.name === name && x.live);
  assert.ok(t, `no live timer ${name}`);
  t.live = false;
  t.fn();
});

// The child of the JSDoc of usePresence: `!isPresent && setTimeout(safeToRemove, 1000)`.
// `how` chooses the variant: 'jsdoc' (no clearTimeout), 'cleanup' (clears it), 'layout' (calls it in a layout effect).
const runs = {};
function Kid({ id, how }) {
  const [isPresent, safeToRemove] = usePresence();
  const effect = how === 'layout' ? useLayoutEffect : useEffect;
  effect(() => {
    if (isPresent) return;
    if (how === 'layout') { safeToRemove(); return; }
    runs[id] = (runs[id] ?? 0) + 1;
    const t = later(`${id}${runs[id]}`, safeToRemove);
    if (how === 'cleanup') return () => clear(t);
  }, [isPresent]);
  return h('div', { 'data-id': id }, id);
}

const ids = (c) => [...c.querySelectorAll('[data-id]')].map((e) => e.dataset.id);

for (const strict of [false, true]) {
  const tag = `strict=${strict}`;
  let root, container, setKeys, completed;
  const mount = async (initial, how, props = {}) => {
    timers = []; for (const k in runs) delete runs[k];
    completed = 0;
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    function Page() {
      const [keys, set] = useState(initial);
      setKeys = set;
      return h(AnimatePresence, { onExitComplete: () => { completed++; }, ...props },
        keys.map((k) => h(Kid, { key: k, id: k, how })));
    }
    await act(() => root.render(strict ? h(StrictMode, null, h(Page)) : h(Page)));
  };
  const keys = (k) => act(() => setKeys(k));
  const unmount = async () => { await act(() => root.unmount()); container.remove(); };

  // Bug 1, AnimatePresence.tla (NoZombies, LayoutExit = TRUE): a child that calls safeToRemove in a
  // layout effect when it stops being present is never removed.
  for (const how of ['cleanup', 'layout']) {
    test(`${tag}: safeToRemove from ${how === 'layout' ? 'a layout effect' : 'an effect (control)'} removes the child`, async () => {
      await mount(['a'], how);
      await keys([]);
      if (how !== 'layout') await fire('a1');
      assert.deepEqual(ids(container), [], 'the removed child is still on screen');
      assert.equal(completed, 1, 'onExitComplete');
      await unmount();
    });
  }

  // Bug 2, AnimatePresence.tla (NoPrematureRemoval, CleanupAnim = FALSE): the timer of an earlier exit
  // calls the safeToRemove of that exit, and ends the child's second exit.
  for (const how of ['cleanup', 'jsdoc']) {
    test(`${tag}: a timer of the first exit while the child exits again, ${how === 'jsdoc' ? 'JSDoc pattern' : 'with clearTimeout (control)'}`, async () => {
      await mount(['a'], how);
      await keys([]);          // exit 1: timer a1
      await keys(['a']);       // back
      await keys([]);          // exit 2: timer a2 (a1 too, unless cleared)
      if (how === 'jsdoc') await fire('a1');
      assert.deepEqual(ids(container), ['a'], 'the second exit is still running, the child stays');
      await fire('a2');
      assert.deepEqual(ids(container), []);
      await unmount();
    });
  }

  // Bug 3, AnimatePresence.tla (NoEarlyExitComplete): the last exit of one batch ends in the same
  // update that removes another child; onExitComplete fires while that one has just started to exit.
  test(`${tag}: onExitComplete fires while another child exits (one batch)`, async () => {
    await mount(['a', 'b'], 'cleanup');
    await keys(['b']);                                  // a exits
    await act(async () => {                             // a is done, and b is removed, in one batch
      const t = timers.find((x) => x.name === 'a1'); t.live = false; t.fn();
      setKeys([]);
    });
    assert.equal(completed, 0, 'onExitComplete fired while b is still exiting');
    await fire('b1');
    assert.deepEqual(ids(container), []);
    assert.equal(completed, 1, 'onExitComplete fires once');
    await unmount();
  });
  test(`${tag}: onExitComplete after a, then b (separate batches, control)`, async () => {
    await mount(['a', 'b'], 'cleanup');
    await keys(['b']);
    await fire('a1');
    assert.equal(completed, 1);
    await keys([]);
    await fire('b1');
    assert.equal(completed, 2);
    await unmount();
  });
}

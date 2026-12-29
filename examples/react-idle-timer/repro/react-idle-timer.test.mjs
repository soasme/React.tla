// Replays the counterexamples of ../*.tla on the published react-idle-timer 5.7.3,
// with real React and jsdom.
//   REACT=18 node --test --test-force-exit react-idle-timer.test.mjs
//   REACT=19 node --test --test-force-exit react-idle-timer.test.mjs
// Each test asserts what must hold, so a failing test is a bug that reproduced.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const major = process.env.REACT ?? '19';
const load = createRequire(join(dirname(fileURLToPath(import.meta.url)), `react-${major}`, 'package.json'));
const { JSDOM } = load('jsdom');
const { window } = new JSDOM('', { url: 'http://localhost/' });
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = load('react');
const { createRoot } = load('react-dom/client');
const { useIdleTimer } = load('react-idle-timer');
const { createElement: h, act, StrictMode } = React;

// The package binds setTimeout when it is loaded, so hand it the mocked ones.
const mockTimers = (t) => {
  t.mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1_000_000 });
  return {
    setTimeout: (...a) => globalThis.setTimeout(...a),
    clearTimeout: (...a) => globalThis.clearTimeout(...a),
    setInterval: (...a) => globalThis.setInterval(...a),
    clearInterval: (...a) => globalThis.clearInterval(...a),
  };
};
const tick = (t, ms) => act(() => { t.mock.timers.tick(ms); });
const fire = (type) => act(() => { document.dispatchEvent(new window.Event(type)); });

// A component that shows the hook's API and its callbacks to the test.
function setup(t, initial, { strict = false } = {}) {
  const timers = mockTimers(t);
  const log = [];
  const api = {};
  let props = initial;
  const Host = ({ p }) => {
    const idle = useIdleTimer({
      timers, eventsThrottle: 0,
      onPrompt: () => log.push('prompt'),
      onIdle: () => log.push('idle'),
      onActive: () => log.push('active'),
      onAction: () => log.push('action'),
      ...p,
    });
    api.idle = idle;
    return null;
  };
  const container = document.createElement('div');
  const root = createRoot(container);
  let unmounted = false;
  // Leave no listeners on the shared document for the next test.
  t.after(() => { if (!unmounted) act(() => root.unmount()); });
  const el = (p) => (strict ? h(StrictMode, null, h(Host, { p })) : h(Host, { p }));
  return {
    log, api,
    mount: () => act(() => root.render(el(props))),
    update: (more) => { props = { ...props, ...more }; return act(() => root.render(el(props))); },
    unmount: () => { unmounted = true; return act(() => root.unmount()); },
  };
}

for (const strict of [false, true]) {
  const sm = `StrictMode ${strict}, React ${major}`;

  // Controls: what the model says holds, holds in real React (and shows that the harness works).
  test(`control: prompt at timeout - promptBeforeIdle, idle at timeout (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 5_999);
    assert.deepEqual(s.log, []);
    await tick(t, 1);
    assert.deepEqual(s.log, ['prompt']);
    await tick(t, 4_000);
    assert.deepEqual(s.log, ['prompt', 'idle']);
    await fire('mousemove');
    assert.deepEqual(s.log, ['prompt', 'idle', 'action', 'active']);
  });
  test(`control: a pause in the prompt, resumed, still ends at idle on time (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 6_000);
    await tick(t, 1_000);
    await act(() => { s.api.idle.pause(); });
    await tick(t, 50_000);
    assert.deepEqual(s.log, ['prompt']);
    await act(() => { s.api.idle.resume(); });
    await tick(t, 2_999);
    assert.deepEqual(s.log, ['prompt']);
    await tick(t, 1);
    assert.deepEqual(s.log, ['prompt', 'idle']);
  });
  test(`control: unmount ends the timers and the listeners (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000, debounce: 1_000 }, { strict });
    await s.mount();
    await fire('mousemove');
    await s.unmount();
    s.log.length = 0;
    await fire('mousemove');
    await tick(t, 50_000);
    assert.deepEqual(s.log, [], 'with an unchanged debounce');
  });

  // Bug 1: pause() and resume() in the quiet phase put the idle timer back at the
  // whole timeout + prompt, and its first expiry then only shows the prompt.
  test(`pause and resume before the prompt keep the prompt and idle times (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 1_000);
    await act(() => { s.api.idle.pause(); });
    await act(() => { s.api.idle.resume(); });
    await tick(t, 5_000); // t = 6 s after the last activity: the prompt is due at 6 s
    assert.deepEqual(s.log, ['prompt'], 'the prompt is late');
    await tick(t, 4_000); // 10 s: idle is due
    assert.deepEqual(s.log, ['prompt', 'idle'], 'idle is late (the prompt shows at 10 s, idle at 14 s)');
  });

  // Bug 8: pause() after the idle timer is due, but before it ran (a late timer: the tab was in the
  // background, the main thread was busy): remaining is 0, and resume() then starts a whole `timeout`.
  test(`pause and resume with the idle timer overdue go idle at once (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 6_000);
    assert.deepEqual(s.log, ['prompt']);
    t.mock.timers.setTime(1_000_000 + 10_000); // the clock is at idle, its timer has not run
    await act(() => { s.api.idle.pause(); });
    await act(() => { s.api.idle.resume(); });
    await tick(t, 100);
    assert.deepEqual(s.log, ['prompt', 'idle'], 'idle, due 100 ms ago, waits another whole timeout');
  });

  // Bug 2: pause() and resume() while the prompt is open leave the events unbound,
  // so when the prompt ends in idle, activity does not wake the timer.
  test(`activity after a pause/resume in the prompt still ends idle (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 6_000);
    assert.deepEqual(s.log, ['prompt']);
    await act(() => { s.api.idle.pause(); });
    await act(() => { s.api.idle.resume(); });
    await tick(t, 4_000);
    assert.deepEqual(s.log, ['prompt', 'idle']);
    await fire('mousemove');
    assert.deepEqual(s.log, ['prompt', 'idle', 'action', 'active'], 'idle, and a mousemove does not wake it');
  });

  // Bug 3: a changed `timeout` restarts the timer, though pause() was called.
  test(`a changed option does not resume a paused timer (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000 }, { strict });
    await s.mount();
    await act(() => { s.api.idle.pause(); });
    await s.update({ timeout: 20_000 });
    assert.equal(s.api.idle.isIdle(), false);
    await tick(t, 30_000);
    assert.deepEqual(s.log, [], 'the timer ran while paused and went idle');
  });

  // Bug 4: the same change while the prompt is open ends the prompt without onActive.
  test(`a changed option while prompted tells the app (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 6_000);
    assert.equal(s.api.idle.isPrompted(), true);
    await s.update({ timeout: 20_000 });
    assert.equal(s.api.idle.isPrompted(), false, 'the hook left the prompt');
    assert.deepEqual(s.log, ['prompt', 'active'], 'the app was never told: its prompt dialog stays open');
  });

  // Bug 5: reset() or activate() from the prompt, before any idle, counts the whole epoch as idle time.
  test(`reset before the first idle does not add idle time (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000 }, { strict });
    await s.mount();
    await tick(t, 1_000);
    await act(() => { s.api.idle.reset(); });
    assert.ok(s.api.idle.getTotalIdleTime() < 1_000, `getTotalIdleTime() = ${s.api.idle.getTotalIdleTime()}`);
  });
  test(`activate from the prompt does not add idle time (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000 }, { strict });
    await s.mount();
    await tick(t, 6_000);
    await act(() => { s.api.idle.activate(); });
    assert.ok(s.api.idle.getIdleTime() < 1_000, `getIdleTime() = ${s.api.idle.getIdleTime()}`);
  });

  // Bug 6: a debounced onAction that outlives the unmount after `debounce` changed.
  test(`onAction does not run after unmount when debounce changed (${sm})`, async (t) => {
    const s = setup(t, { timeout: 100_000, debounce: 1_000 }, { strict });
    await s.mount();
    await s.update({ debounce: 2_000 });
    await fire('mousemove');
        await s.unmount();
    s.log.length = 0;
    await tick(t, 5_000);
    assert.deepEqual(s.log, [], 'onAction ran after unmount');
  });

  // Bug 7: stopOnIdle with a prompt: idle but still prompted.
  test(`not prompted once idle (${sm})`, async (t) => {
    const s = setup(t, { timeout: 10_000, promptBeforeIdle: 4_000, stopOnIdle: true }, { strict });
    await s.mount();
    await tick(t, 6_000);
    await tick(t, 4_000);
    assert.deepEqual(s.log, ['prompt', 'idle']);
    assert.equal(s.api.idle.isIdle(), true);
    assert.equal(s.api.idle.isPrompted(), false, 'isPrompted() is true while idle');
  });
}

// Two "tabs" in one window: the same crossTab channel name, one element each.
// The BroadcastChannel is the package's polyfill (jsdom has none): a message reaches
// the other tab on a later turn of the event loop, which is the async world event.
function tabs(t, timeoutMs, { strict = false, extra = {} } = {}) {
  const timers = mockTimers(t);
  const make = (name) => {
    const el = document.createElement('div');
    document.body.appendChild(el);
    const log = [];
    const api = {};
    const Host = () => {
      api.idle = useIdleTimer({
        timers, eventsThrottle: 0, crossTab: true, name: 'tabs', element: el, timeout: timeoutMs,
        onIdle: () => log.push('idle'), onActive: () => log.push('active'), ...extra,
      });
      return null;
    };
    const root = createRoot(document.createElement('div'));
    t.after(() => { act(() => root.unmount()); el.remove(); });
    return { el, log, api, mount: () => act(() => root.render(strict ? h(StrictMode, null, h(Host)) : h(Host))) };
  };
  return { A: make('A'), B: make('B') };
}
const flush = () => act(() => new Promise((r) => setImmediate(r)));

for (const strict of [false, true]) {
  // Bug 9: a tab that opens later does not know the tab that opened earlier, so when its
  // own timer runs out it is idle for "all tabs" while the user works in the first one.
  test(`a tab opened later is not idle while another tab is active (StrictMode ${strict}, React ${major})`, async (t) => {
    const { A, B } = tabs(t, 10_000, { strict });
    await A.mount();
    await flush();
    await B.mount();
    await flush();
    for (let i = 0; i < 12; i++) { // the user works in tab A for 12 s
      await tick(t, 1_000);
      await act(() => { A.el.dispatchEvent(new window.Event('mousemove')); });
      await flush();
    }
    assert.deepEqual(A.log, [], 'tab A (active) was idle');
    assert.deepEqual(B.log, [], 'tab B said idle while the user was active in tab A');
  });
}

for (const strict of [false, true]) {
  // Bug 9, second form: A's timer runs out while the user is in B, so every tab hears "A is idle".
  // The user then works in A. Activity in A is not sent to the other tabs, so B goes idle.
  test(`a tab is not idle while the user is back in a tab that was idle before (StrictMode ${strict}, React ${major})`, async (t) => {
    const { A, B } = tabs(t, 10_000, { strict });
    await A.mount(); await flush();
    await B.mount(); await flush();
    for (let i = 0; i < 9; i++) { // the user works in tab B until second 9
      await tick(t, 1_000);
      await act(() => { B.el.dispatchEvent(new window.Event('mousemove')); });
      await flush();
    }
    await tick(t, 1_000); // second 10: A's timer runs out; B is active, so A is not idle for all tabs
    await flush();
    assert.deepEqual(A.log, []);
    for (let i = 0; i < 8; i++) { // the user is now in tab A until second 18
      await tick(t, 1_000);
      await act(() => { A.el.dispatchEvent(new window.Event('mousemove')); });
      await flush();
    }
    await tick(t, 1_000); // second 19: B's timer runs out
    await flush();
    assert.deepEqual(B.log, [], 'tab B said idle while the user was active in tab A');
  });

  // The way out that the package offers: with syncTimers, activity is sent to the other tabs.
  test(`with syncTimers no tab is idle while another is active (StrictMode ${strict}, React ${major})`, async (t) => {
    const { A, B } = tabs(t, 10_000, { strict, extra: { syncTimers: 1_000 } });
    await A.mount(); await flush();
    await B.mount(); await flush();
    for (let i = 0; i < 12; i++) {
      await tick(t, 1_000);
      await act(() => { A.el.dispatchEvent(new window.Event('mousemove')); });
      await flush();
    }
    assert.deepEqual([A.log, B.log], [[], []]);
  });
}

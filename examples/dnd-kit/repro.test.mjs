// Real-React repros for the bugs in docs/bugs-found/dnd-kit.md, on
// @dnd-kit/core 6.3.1 and @dnd-kit/sortable 10.0.0 from npm, in jsdom.
// The tests of bugs fail on purpose; the controls pass.
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

globalThis.IS_REACT_ACT_ENVIRONMENT = true;
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { DndContext, PointerSensor, KeyboardSensor, useSensor, useSensors, useDraggable, useDndContext } =
  await import('@dnd-kit/core');
const { createElement: h, act, StrictMode, useRef } = React;
const strict = process.env.STRICT === '1';
console.log(`react ${React.version}, StrictMode ${strict}`);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// A fresh jsdom for each test, so that a listener one test leaks cannot reach the next.
function setup({ delay, cancelDrop, handlers = {} } = {}) {
  const dom = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true });
  const { window } = dom;
  Object.assign(globalThis, { window, document: window.document,
    requestAnimationFrame: window.requestAnimationFrame.bind(window), cancelAnimationFrame: window.cancelAnimationFrame.bind(window) });
  // Count the listeners that are left on the document and the window.
  const live = {};
  for (const target of [window.document, window]) {
    const add = target.addEventListener.bind(target);
    const remove = target.removeEventListener.bind(target);
    target.addEventListener = (type, fn, opts) => { (live[type] ??= new Set()).add(fn); add(type, fn, opts); };
    target.removeEventListener = (type, fn, opts) => { live[type]?.delete(fn); remove(type, fn, opts); };
  }
  const calls = [];
  const log = (name) => (e) => { calls.push(name); handlers[name]?.(e); };
  const probe = { current: null };
  function Probe() {
    probe.current = useDndContext();
    return null;
  }
  function Item() {
    const { setNodeRef, listeners, attributes } = useDraggable({ id: 'a' });
    return h('button', { ref: setNodeRef, ...listeners, ...attributes, id: 'item' }, 'a');
  }
  function Dnd() {
    const sensors = useSensors(
      useSensor(PointerSensor, delay ? { activationConstraint: { delay, tolerance: 5 } } : undefined),
      useSensor(KeyboardSensor),
    );
    return h(DndContext, {
      sensors,
      cancelDrop,
      onDragStart: log('start'), onDragEnd: log('end'), onDragCancel: log('cancel'), onDragAbort: log('abort'),
    }, h(Item), h(Probe));
  }
  const container = window.document.createElement('div');
  window.document.body.append(container);
  const root = createRoot(container);
  const wrap = (el) => (strict ? h(StrictMode, null, el) : el);
  let baseline = {};
  // mouseover and mouseout are added by React DOM itself, not by dnd-kit.
  const count = () => Object.fromEntries(Object.entries(live).filter(([k, s]) => s.size && !['mouseover', 'mouseout'].includes(k)).map(([k, s]) => [k, s.size]));
  const mount = async () => { await act(() => root.render(wrap(h(Dnd)))); baseline = count(); };
  const unmount = () => act(() => root.render(wrap(h('p', null, 'gone'))));
  const button = () => window.document.getElementById('item');
  const mouse = (type, target = button()) => {
    const e = new window.MouseEvent(type, { bubbles: true, cancelable: true, button: 0, clientX: 5, clientY: 5 });
    Object.defineProperty(e, 'isPrimary', { value: true });
    return act(() => { target.dispatchEvent(e); });
  };
  const key = (code, target = window.document) =>
    act(() => { target.dispatchEvent(new window.KeyboardEvent('keydown', { code, bubbles: true, cancelable: true })); });
  // The listeners added since the mount (React's and the sensors' own ones at mount are not counted).
  const leftOn = () => Object.fromEntries(Object.entries(count())
    .map(([k, n]) => [k, n - (baseline[k] ?? 0)]).filter(([, n]) => n > 0));
  return { window, calls, probe, mount, unmount, button, mouse, key, leftOn, live,
           resize: () => act(() => { window.dispatchEvent(new window.Event('resize')); }),
           done: async () => { await act(async () => { root.unmount(); await sleep(60); }); window.close(); } };
}

// Bug 1. measureDroppableContainers() with no ids sets the queue to [], and the
// effect that empties it tests queue.length > 0, so it never does.
test('bug 1: measuringScheduled is false when no drag is going on', async () => {
  const t = setup();
  await t.mount();
  assert.equal(t.probe.current.measuringScheduled, false, 'before any drag');
  await t.mouse('pointerdown');
  await t.mouse('pointermove', t.window.document);
  await t.mouse('pointerup', t.window.document);
  await act(async () => { await sleep(60); });
  assert.deepEqual(t.calls, ['start', 'end']);
  assert.equal(t.probe.current.active, null);
  assert.equal(t.probe.current.measuringScheduled, false, 'after the drag ended');
  await t.done();
});

test('control 1: a measure with ids does empty the queue', async () => {
  const t = setup();
  await t.mount();
  await act(async () => { t.probe.current.measureDroppableContainers(['a']); });
  await act(async () => { await sleep(10); });
  assert.equal(t.probe.current.measuringScheduled, false);
  await t.done();
});

// Bug 2. Nothing detaches the sensor instance when DndContext unmounts.
test('bug 2: no onDragEnd after DndContext unmounted (keyboard sensor)', async () => {
  const t = setup();
  await t.mount();
  await t.key('Space', t.button());
  await act(async () => { await sleep(10); });
  assert.deepEqual(t.calls, ['start']);
  await t.unmount();
  await t.key('Enter');
  assert.deepEqual(t.calls, ['start'], 'onDragEnd ran after the unmount');
  await t.done();
});

test('bug 2: no onDragEnd after DndContext unmounted (pointer sensor)', async () => {
  const t = setup();
  await t.mount();
  await t.mouse('pointerdown');
  await t.unmount();
  await t.mouse('pointerup', t.window.document);
  assert.deepEqual(t.calls, ['start'], 'onDragEnd ran after the unmount');
  await t.done();
});

test('bug 2: no onDragEnd after DndContext unmounted (cancelDrop still pending)', async () => {
  let release;
  const t = setup({ cancelDrop: () => new Promise((r) => { release = r; }) });
  await t.mount();
  await t.mouse('pointerdown');
  await t.mouse('pointerup', t.window.document);   // the handler waits for cancelDrop
  await t.unmount();
  await act(async () => { release(false); await sleep(5); });
  assert.deepEqual(t.calls, ['start'], 'onDragEnd ran after the unmount');
  await t.done();
});

test('bug 2: no listener left on the document after DndContext unmounted', async () => {
  const t = setup();
  await t.mount();
  await t.key('Space', t.button());
  await act(async () => { await sleep(10); });
  await t.unmount();
  await act(async () => { await sleep(60); });
  assert.deepEqual(t.leftOn(), {}, 'listeners of the sensor are still attached');
  await t.done();
});

test('control 2: the drag ends, no unmount: onDragEnd once, no listener left', async () => {
  const t = setup();
  await t.mount();
  await t.key('Space', t.button());
  await act(async () => { await sleep(10); });
  await t.key('Enter');
  await act(async () => { await sleep(60); });
  assert.deepEqual(t.calls, ['start', 'end']);
  assert.deepEqual(t.leftOn(), {});
  await t.done();
});

// Bug 3. A pointer sensor keeps its document keydown listener 50 ms after it ends.
test('bug 3: Escape within 50 ms of pointerup does not give a second outcome (cancelDrop)', async () => {
  let release;
  const t = setup({ cancelDrop: () => new Promise((r) => { release = r; }) });
  await t.mount();
  await t.mouse('pointerdown');
  await t.mouse('pointerup', t.window.document);   // handler waits for cancelDrop
  await t.key('Escape');
  await act(async () => { release(false); await sleep(5); });
  assert.equal(t.calls.filter((c) => c === 'end' || c === 'cancel').length, 1, `calls: ${t.calls}`);
  await t.done();
});

test('bug 3: Escape within 50 ms of a released pending drag aborts it once (delay)', async () => {
  const t = setup({ delay: 5000 });
  await t.mount();
  await t.mouse('pointerdown');
  await t.mouse('pointerup', t.window.document);
  await t.key('Escape');
  assert.deepEqual(t.calls, ['abort'], `calls: ${t.calls}`);
  await t.done();
});

test('control 3: Escape after the 50 ms does nothing', async () => {
  const t = setup({ delay: 5000 });
  await t.mount();
  await t.mouse('pointerdown');
  await t.mouse('pointerup', t.window.document);
  await act(async () => { await sleep(80); });
  await t.key('Escape');
  assert.deepEqual(t.calls, ['abort']);
  await t.done();
});

// The keyboard sensor calls setTimeout(fn) with no delay. This holds those calls
// back until the test releases them, to put a browser event before the timer.
function holdTimeouts() {
  const real = globalThis.setTimeout;
  const held = [];
  globalThis.setTimeout = (fn, ms, ...args) => (ms === undefined ? (held.push(fn), 0) : real(fn, ms, ...args));
  return { release: () => { globalThis.setTimeout = real; held.splice(0).forEach((fn) => fn()); }, restore: () => { globalThis.setTimeout = real; } };
}

// Bug 4. The keyboard sensor adds its keydown listener in a setTimeout after
// the constructor, even when it has been cancelled in the meantime.
test('bug 4: a cancelled keyboard sensor leaves no keydown listener', async () => {
  const t = setup();
  await t.mount();
  // Space starts the drag; the window resizes before the sensor's setTimeout(0) runs.
  const timers = holdTimeouts();
  await t.key('Space', t.button());
  await t.resize();
  assert.deepEqual(t.calls, ['start', 'cancel']);
  timers.release();
  await act(async () => { await sleep(20); });
  assert.equal(t.leftOn().keydown, undefined, 'keydown listener of a cancelled drag');
  await t.done();
});

test('bug 4: Enter does not end a pointer drag through a cancelled keyboard sensor', async () => {
  const t = setup();
  await t.mount();
  // Space starts the drag; the window resizes before the sensor's setTimeout(0) runs.
  const timers = holdTimeouts();
  await t.key('Space', t.button());
  await t.resize();
  timers.release();
  await act(async () => { await sleep(20); });
  await t.mouse('pointerdown');
  await t.key('Enter');
  assert.deepEqual(t.calls, ['start', 'cancel', 'start'], `calls: ${t.calls}`);
  await t.done();
});

test('control 4: with no cancelled keyboard sensor, Enter does not end a pointer drag', async () => {
  const t = setup();
  await t.mount();
  await t.mouse('pointerdown');
  await t.key('Enter');
  assert.deepEqual(t.calls, ['start']);
  await t.done();
});

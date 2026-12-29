// Real-React repros for the bugs in docs/bugs-found/valtio.md.
// valtio 2.3.2 from npm; React from node_modules (npm run react:18 | react:19).
// The bug tests fail on purpose: each asserts what should happen.
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { proxy, snapshot, subscribe, useSnapshot } = await import('valtio');
const { createElement: h, act, Component, StrictMode, startTransition, useState, useSyncExternalStore } = React;
console.log('react', React.version);

// An error boundary shows what it caught, and the expected error is not noise.
class Boundary extends Component {
  state = { err: null };
  static getDerivedStateFromError(err) { return { err }; }
  render() { return this.state.err ? h('b', null, 'caught ' + this.state.err.message) : this.props.children; }
}
const origError = console.error;
console.error = (...a) => { if (!/boom|The above error|Error: Uncaught|Consider adding an error boundary/.test(String(a[0]))) origError(...a); };

for (const strict of [false, true]) {
  const mount = async (el) => {
    const container = document.createElement('div');
    await act(() => createRoot(container).render(strict ? h(StrictMode, null, el) : el));
    return container;
  };
  const tag = `strict=${strict}`;

  // Bug 1, ValtioSnapCache.tla: a getter throws while snapshot() fills the snapshot.
  const makeState = () => proxy({
    user: { name: 'ann' },
    label: 'L',
    get title() { return this.user.name.toUpperCase(); }, // throws when user is null
    after: 'z',
  });

  test(`${tag}: snapshot() throws every time the getter throws`, () => {
    const state = makeState();
    snapshot(state);
    state.user = null;
    assert.throws(() => snapshot(state), /null/, 'first call throws');
    const second = (() => { try { return Object.keys(snapshot(state)); } catch (e) { return 'threw'; } })();
    assert.equal(second, 'threw', `second call at the same version returned a snapshot with keys ${JSON.stringify(second)}`);
  });

  test(`${tag}: a component whose getter throws keeps showing the error, not half a snapshot`, async () => {
    const state = makeState();
    const C = () => { const s = useSnapshot(state); return h('i', null, `title=${s.title} label=${s.label} after=${s.after}`); };
    const container = await mount(h(Boundary, null, h(C)));
    assert.match(container.textContent, /title=ANN/);
    await act(async () => { state.user = null; });
    assert.match(container.textContent, /caught/, `the screen shows: ${container.textContent}`);
  });

  test(`${tag}: control, a getter that does not throw`, async () => {
    const state = proxy({ n: 1, get double() { return this.n * 2; } });
    const C = () => { const s = useSnapshot(state); return h('i', null, `n=${s.n} double=${s.double}`); };
    const container = await mount(h(C));
    await act(async () => { state.n = 2; });
    assert.equal(container.textContent, 'n=2 double=4');
  });

  // Bug 2, ValtioSnapshot.tla Sync=TRUE Thrower=TRUE: a sync listener that throws.
  const syncCase = async (withThrower, notifyInSync) => {
    const state = proxy({ n: 0 });
    if (withThrower) subscribe(state, () => { throw new Error('boom: listener bug'); }, true);
    const C = () => { const s = useSnapshot(state, { sync: notifyInSync }); return h('i', null, 'n=' + s.n); };
    const container = await mount(h(C));
    try { state.n = 1; } catch { /* the write throws into the caller, as an uncaught error in a timer would */ }
    await act(async () => {});
    return { screen: container.textContent, store: state.n };
  };
  test(`${tag}: a throwing sync listener added first does not hide a write from a sync useSnapshot`, async () => {
    const r = await syncCase(true, true);
    assert.equal(r.store, 1);
    assert.equal(r.screen, 'n=1', `store holds ${r.store}, screen shows ${r.screen}`);
  });
  test(`${tag}: control, no throwing listener`, async () => {
    const r = await syncCase(false, true);
    assert.equal(r.screen, 'n=1');
  });
  test(`${tag}: the same for a batched useSnapshot, which comes after the throwing listener`, async () => {
    const r = await syncCase(true, false);
    assert.equal(r.screen, 'n=1', `store holds ${r.store}, screen shows ${r.screen}`);
  });
  test(`${tag}: control, batched useSnapshot without the throwing listener`, async () => {
    const r = await syncCase(false, false);
    assert.equal(r.screen, 'n=1');
  });

  // Bug 3, found by reading react.ts: not in a model (see the report). A
  // transition render of a useSnapshot component, after a write to a property
  // it does not read, is thrown away and rendered again at once.
  const transitionRenders = async (hook) => {
    const state = proxy({ a: 0, b: 0 });
    let renders = 0, setN;
    const useRead = hook === 'valtio'
      ? () => useSnapshot(state).a
      : () => useSyncExternalStore((cb) => subscribe(state, cb), () => snapshot(state).a);
    const C = ({ n }) => { const a = useRead(); renders++; return h('i', null, `a${a} n${n}`); };
    const P = () => { const [n, s] = useState(0); setN = s; return h(C, { n }); };
    const container = await mount(h(P));
    await act(async () => { state.b++; });       // b is never read by C
    const before = renders;
    await act(async () => { startTransition(() => setN(1)); });
    return { renders: renders - before, screen: container.textContent };
  };
  test(`${tag}: a transition renders a useSnapshot component once after an unread property changed`, async () => {
    const control = await transitionRenders('uSES');
    const valtio = await transitionRenders('valtio');
    assert.equal(valtio.screen, 'a0 n1');
    assert.equal(valtio.renders, control.renders, `renders: valtio ${valtio.renders}, plain useSyncExternalStore ${control.renders}`);
  });
  test(`${tag}: control, no change before the transition`, async () => {
    const state = proxy({ a: 0, b: 0 });
    let renders = 0, setN;
    const C = ({ n }) => { const s = useSnapshot(state); renders++; return h('i', null, `a${s.a} n${n}`); };
    const P = () => { const [n, s] = useState(0); setN = s; return h(C, { n }); };
    await mount(h(P));
    const before = renders;
    await act(async () => { startTransition(() => setN(1)); });
    const control = await transitionRenders('uSES');
    assert.equal(renders - before, control.renders);
  });
}

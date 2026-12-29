// Real-React repros for the bugs the models in this directory report.
// jotai 3.1.1 from npm, React from node_modules (npm run react:18 | react:19).
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { atom, createStore, useAtomValue } = await import('jotai');
const { createElement: h, act, StrictMode, Suspense } = React;
console.log('react', React.version);

const deferred = () => {
  let resolve;
  const promise = new Promise((r) => (resolve = r));
  return { promise, resolve };
};

for (const strict of [false, true]) {
  const mount = async (el) => {
    const container = document.createElement('div');
    await act(() => createRoot(container).render(strict ? h(StrictMode, null, el) : el));
    return container;
  };
  const app = (a, s1, s2) => {
    const V = ({ store }) => h('i', null, 'value:' + useAtomValue(a, { store }));
    return h('div', null,
      h(Suspense, { fallback: 'fallback1,' }, h(V, { store: s1 })),
      h(Suspense, { fallback: 'fallback2' }, h(V, { store: s2 })));
  };

  // JotaiSuspense.tla, the trace the checker prints: store 1's atom moves from
  // promise P to Q. P settles. Q never does. Store 2 still holds P.
  test(`strict=${strict}: store 2 holds a settled promise but stays suspended`, async () => {
    const s1 = createStore();
    const s2 = createStore();
    const P = deferred();
    const Q = deferred(); // a request that hangs
    const src = atom(1);
    const a = atom((get) => (get(src) === 1 ? P.promise : Q.promise));
    const container = await mount(app(a, s1, s2));
    await act(async () => s1.set(src, 2)); // the abort handler of store 1 moves the shared CP to Q
    await act(async () => P.resolve('P'));
    assert.match(container.textContent, /fallback1,value:P/, `store 2 holds P, and P is settled: ${container.textContent}`);
  });

  // The same fault from the other side: store 2's atom moves to Q and Q
  // settles. P, which store 1 holds, never settles.
  test(`strict=${strict}: store 2 holds a settled promise Q but stays suspended`, async () => {
    const s1 = createStore();
    const s2 = createStore();
    const P = deferred(); // a request that hangs
    const Q = deferred();
    const src = atom(1);
    const a = atom((get) => (get(src) === 1 ? P.promise : Q.promise));
    const container = await mount(app(a, s1, s2));
    await act(async () => s2.set(src, 2));
    await act(async () => Q.resolve('Q'));
    assert.match(container.textContent, /fallback1,value:Q/, container.textContent);
  });

  // Control: one store, same sequence. The CP follows the atom and the page recovers.
  test(`strict=${strict}: control, one store recovers`, async () => {
    const s1 = createStore();
    const P = deferred();
    const Q = deferred();
    const src = atom(1);
    const a = atom((get) => (get(src) === 1 ? P.promise : Q.promise));
    const V = () => h('i', null, 'value:' + useAtomValue(a, { store: s1 }));
    const container = await mount(h(Suspense, { fallback: 'fallback' }, h(V)));
    await act(async () => s1.set(src, 2));
    await act(async () => Q.resolve('Q'));
    assert.equal(container.textContent, 'value:Q');
  });

  // The page leaves the stuck state only when the stale promise settles.
  test(`strict=${strict}: the stuck store recovers once P settles`, async () => {
    const s1 = createStore();
    const s2 = createStore();
    const P = deferred();
    const Q = deferred();
    const src = atom(1);
    const a = atom((get) => (get(src) === 1 ? P.promise : Q.promise));
    const container = await mount(app(a, s1, s2));
    await act(async () => s2.set(src, 2));
    await act(async () => Q.resolve('Q'));
    assert.match(container.textContent, /fallback2/);
    await act(async () => P.resolve('P'));
    assert.equal(container.textContent, 'value:Pvalue:Q');
  });
}

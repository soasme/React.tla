// Scenarios that were checked against jotai 3.1.1 in real React and PASS: no bug found.
// A: store write between render and the subscribing effect. B: async atom, newer promise
// settles first. C: resolved value replaced by promises. D: atom prop swap plus store write.
// E: store writes from a layout effect. F: unmount, write, remount. G: async atom in a transition.
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';
const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { atom, createStore, useAtomValue, useAtom } = Object.assign({}, await import('jotai'));
const { createElement: h, useState, useEffect, act, StrictMode, Suspense, startTransition } = React;
const mount = async (el, strict) => { const c = document.createElement('div'); const root = createRoot(c); await act(() => root.render(strict ? h(StrictMode,null,el) : el)); return {c, root}; };
const deferred = () => { let resolve; const p = new Promise(r => resolve = r); return {p, resolve}; };
for (const strict of [false,true]) {
test('A sync set between render and effect, strict='+strict, async () => {
  const store = createStore(); const a = atom(1);
  function Child(){ useEffect(()=>{ store.set(a, 2); },[]); return null; }
  function V(){ const v = useAtomValue(a,{store}); return h('div',null,v,h(Child)); }
  const {c} = await mount(h(V), strict);
  assert.equal(c.textContent, '2');
});
test('B async set while pending, strict='+strict, async () => {
  const store = createStore(); const ds=[]; const src = atom(1);
  const a = atom(async (get) => { const s = get(src); const d = deferred(); ds.push({s,...d}); return d.p.then(()=>s); });
  function V(){ return h('div',null,useAtomValue(a,{store})); }
  const {c} = await mount(h(Suspense,{fallback:'fb'},h(V)), strict);
  assert.equal(c.textContent,'fb');
  await act(async()=>{ store.set(src,2); });
  // resolve out of order: newest first, then older
  await act(async()=>{ ds[ds.length-1].resolve(); });
  await act(async()=>{ ds[0].resolve(); });
  assert.equal(c.textContent,'2');
});
test('C resolved then replaced by promise, strict='+strict, async () => {
  const store = createStore(); const ds=[]; const src = atom(1);
  const a = atom((get) => { const s = get(src); if (s===1) return 'one'; const d = deferred(); ds.push(d); return d.p; });
  function V(){ return h('div',null,useAtomValue(a,{store})); }
  const {c} = await mount(h(Suspense,{fallback:'fb'},h(V)), strict);
  assert.equal(c.textContent,'one');
  await act(async()=>{ store.set(src,2); });
  await act(async()=>{ store.set(src,3); });
  await act(async()=>{ ds[1].resolve('three'); });
  await act(async()=>{ ds[0].resolve('two'); });
  assert.equal(c.textContent,'three');
});
test('D atom prop swap with store change, strict='+strict, async () => {
  const store = createStore(); const a=atom('a'), b=atom('b');
  let setW; function V(){ const [w,s]=useState(a); setW=s; return h('div',null,useAtomValue(w,{store})); }
  const {c} = await mount(h(V), strict);
  await act(async()=>{ setW(()=>b); });
  await act(async()=>{ store.set(b,'b2'); });
  assert.equal(c.textContent,'b2');
  await act(async()=>{ setW(()=>a); store.set(a,'a2'); });
  assert.equal(c.textContent,'a2');
});
test('E set in layout before subscribe / during render commit, strict='+strict, async () => {
  const store = createStore(); const a=atom(0);
  function V(){ const v=useAtomValue(a,{store}); React.useLayoutEffect(()=>{ store.set(a,v+1<3?v+1:3) }); return h('div',null,v); }
  const {c} = await mount(h(V), strict);
  assert.equal(c.textContent,'3');
});
test('F unmount remount store change, strict='+strict, async () => {
  const store = createStore(); const a=atom(0);
  function V(){ return h('div',null,useAtomValue(a,{store})); }
  const {c,root} = await mount(h(V), strict);
  await act(()=>root.render(null)); store.set(a,5);
  await act(()=>root.render(strict?h(StrictMode,null,h(V)):h(V)));
  assert.equal(c.textContent,'5');
});
test('G transition async derived, strict='+strict, async () => {
  const store = createStore(); const ds=[]; const src=atom(1);
  const a = atom(async (get)=>{ const s=get(src); const d=deferred(); ds.push({s,...d}); await d.p; return s;});
  let setSrc = (v)=>store.set(src,v);
  function V(){ return h('div',null,useAtomValue(a,{store})); }
  const {c} = await mount(h(Suspense,{fallback:'fb'},h(V)), strict);
  await act(async()=>{ ds[0].resolve(); });
  assert.equal(c.textContent,'1');
  await act(async()=>{ startTransition(()=>setSrc(2)); });
  await act(async()=>{ ds[1].resolve(); });
  assert.equal(c.textContent,'2');
});
}

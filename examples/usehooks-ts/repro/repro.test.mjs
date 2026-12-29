// Replays the counterexamples of ../*.tla on the published usehooks-ts 3.1.1
// and real React. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test repro.test.mjs
//
// A test fails when the hook breaks its invariant. The last three are
// controls: hooks the models found no bug in.
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');

const { window } = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/' });
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
// jsdom has no StorageEvent constructor on globalThis, which the hook uses.
globalThis.StorageEvent = window.StorageEvent;

const React = require('react');
const { createRoot } = require('react-dom/client');
const hooks = await import(pathToFileURL(require.resolve('usehooks-ts')).href);
const { createElement: h, useState, useEffect, useRef, act, StrictMode } = React;
const { useDebounceCallback, useEventListener, useLocalStorage, useInterval, useTimeout } = hooks;
console.log(`react ${React.version}, usehooks-ts ${require('usehooks-ts/package.json').version}`);

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const tick = (ms) => act(() => sleep(ms));
const strict = process.env.STRICT === '1';

async function mount(element) {
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  await act(() => root.render(strict ? h(StrictMode, null, element) : element));
  return {
    container,
    root,
    rerender: (el) => act(() => root.render(strict ? h(StrictMode, null, el) : el)),
    unmount: () => act(() => root.unmount()),
  };
}

// ---- useDebounceCallback -------------------------------------------------

test('useDebounceCallback: isPending() is false when nothing is waiting', async () => {
  let debounced;
  function C() {
    debounced = useDebounceCallback(() => {}, 30);
    return null;
  }
  const app = await mount(h(C));
  const before = debounced.isPending();       // nothing was ever called
  debounced();
  await tick(80);                             // it has run
  const after = debounced.isPending();
  await app.unmount();
  assert.deepEqual({ before, after }, { before: false, after: false });
});

test('useDebounceCallback: a pending call does not run after unmount', async () => {
  const ran = [];
  let debounced;
  function C() {
    const fn = useRef((x) => ran.push(x)).current;   // a stable func
    debounced = useDebounceCallback(fn, 30);
    return null;
  }
  const app = await mount(h(C));
  debounced('x');
  await app.unmount();                        // the hook's useUnmount cancels
  await tick(80);
  assert.deepEqual(ran, []);
});

test('useDebounceCallback: calls before and after a re-render with a new func are one call', async () => {
  const ran = [];
  let debounced;
  function C() {
    const [n, setN] = useState(0);
    // An inline func, as in most code: a new function on every render.
    debounced = useDebounceCallback((x) => ran.push(x), 60);
    return h('button', { onClick: () => { setN(n + 1); } }, n);
  }
  const app = await mount(h(C));
  debounced('a');                             // typed, then the component renders
  await act(() => app.container.querySelector('button').click());
  debounced('b');                             // typed again within the delay
  await tick(150);
  await app.unmount();
  assert.deepEqual(ran, ['b']);
});

// ---- useEventListener ----------------------------------------------------

function Panel({ onClick, initialOpen = false }) {
  const [open, setOpen] = useState(initialOpen);
  const ref = useRef(null);
  useEventListener('click', onClick, ref);
  return h('div', null,
    h('button', { id: 'toggle', onClick: () => setOpen((o) => !o) }, 'toggle'),
    open ? h('div', { id: 'panel', ref }) : null);
}
const click = (el) => act(() => { el.dispatchEvent(new window.MouseEvent('click', { bubbles: true })); });

test('useEventListener: with a ref, a click outside the element is not heard', async () => {
  const heard = [];
  const app = await mount(h(Panel, { onClick: (e) => heard.push(e.target.id || e.target.tagName) }));
  await click(app.container.querySelector('#toggle'));   // the <div ref> appears later
  heard.length = 0;
  await click(document.body);                            // outside the element
  await app.unmount();
  assert.deepEqual(heard, []);
});

test('useEventListener: the listener follows a new element', async () => {
  const heard = [];
  const app = await mount(h(Panel, { initialOpen: true, onClick: (e) => heard.push(e.target.id) }));
  const toggle = () => click(app.container.querySelector('#toggle'));
  await toggle();                                        // <div> hidden
  await toggle();                                        // shown again, a new element
  heard.length = 0;
  await click(app.container.querySelector('#panel'));
  await app.unmount();
  assert.deepEqual(heard, ['panel']);
});

// ---- useLocalStorage -----------------------------------------------------

test('useLocalStorage: an effect on [key, value] never sees the value of the previous key', async () => {
  window.localStorage.clear();
  window.localStorage.setItem('a', JSON.stringify('value of a'));
  window.localStorage.setItem('b', JSON.stringify('value of b'));
  const seen = [];
  const shown = [];
  function C({ k }) {
    const [value] = useLocalStorage(k, 'initial');
    useEffect(() => { seen.push([k, value]); }, [k, value]);
    shown.push([k, value]);                              // what each render returns
    return h('p', null, `${k}:${value}`);
  }
  const app = await mount(h(C, { k: 'a' }));
  await app.rerender(h(C, { k: 'b' }));
  await app.unmount();
  const torn = (list) => list.filter(([k, v]) => v !== `value of ${k}`);
  assert.deepEqual({ effects: torn(seen), renders: torn(shown) }, { effects: [], renders: [] });
});

// ---- controls: no bug found in the models --------------------------------

test('control, useInterval: ticks stop on unmount and call the latest callback', async () => {
  const calls = [];
  function C({ cb }) { useInterval(cb, 20); return null; }
  const app = await mount(h(C, { cb: () => calls.push('old') }));
  await app.rerender(h(C, { cb: () => calls.push('new') }));
  await tick(70);
  await app.unmount();
  const n = calls.length;
  await tick(70);
  assert.ok(n > 0 && calls.every((c) => c === 'new'), `calls: ${calls}`);
  assert.equal(calls.length, n, 'no tick after unmount');
});

test('control, useTimeout: no call after unmount, and one call otherwise', async () => {
  const calls = [];
  function C({ delay }) { useTimeout(() => calls.push(delay), delay); return null; }
  const app = await mount(h(C, { delay: 20 }));
  await tick(70);
  assert.deepEqual(calls, [20]);
  await app.rerender(h(C, { delay: 40 }));
  await app.unmount();
  await tick(90);
  assert.deepEqual(calls, [20]);
});

test('control, useInterval: a null delay stops the interval', async () => {
  let n = 0;
  function C({ delay }) { useInterval(() => { n++; }, delay); return null; }
  const app = await mount(h(C, { delay: 20 }));
  await tick(70);
  await app.rerender(h(C, { delay: null }));
  const at = n;
  await tick(70);
  await app.unmount();
  assert.ok(at > 0);
  assert.equal(n, at);
});

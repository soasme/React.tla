// Real-React repros for docs/bugs-found/react-redux.md.
// react-redux 9.3.3 and redux 5.0.1 from npm; React from node_modules (npm run react:18 | react:19).
// The bug tests fail on purpose: each asserts what should happen. The controls pass.
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { Provider, useSelector } = await import('react-redux');
const { createStore } = await import('redux');
const { createElement: h, act, Component, StrictMode, startTransition, useState, useEffect, useLayoutEffect } = React;
console.log('react', React.version);

class Boundary extends Component {
  state = { err: null };
  static getDerivedStateFromError(err) { return { err }; }
  render() { return this.state.err ? h('b', null, 'caught ' + this.state.err.message) : this.props.children; }
}
// Expected errors are not noise.
const origError = console.error;
console.error = (...a) => { if (!/zombie|The above error|Error: Uncaught|Consider adding an error boundary|Cannot read properties/.test(String(a[0]))) origError(...a); };

// A store whose state is { lists: { a: [...], b: [...] } }; `subscribers()` counts live store listeners.
const listsStore = (lists) => {
  const store = createStore((s = { lists }, action) =>
    action.type === 'push' ? { lists: { ...s.lists, [action.list]: [...s.lists[action.list], action.item] } } : s);
  let live = 0;
  const subscribe = store.subscribe;
  store.subscribe = (fn) => {
    live++;
    const off = subscribe(fn);
    let done = false;
    return () => { if (!done) { done = true; live--; } off(); };
  };
  store.subscribers = () => live;
  return store;
};

for (const strict of [false, true]) {
  const mount = async (el) => {
    const container = document.createElement('div');
    const root = createRoot(container);
    await act(() => root.render(strict ? h(StrictMode, null, el) : el));
    return { container, root };
  };
  const tag = `strict=${strict}`;
  const sameLength = (a, b) => a.length === b.length;

  // ---- Bug 1, ReduxSelector.tla: equalityFn compares across selectors and stores ----
  const Panel = ({ listId, eq }) => {
    const items = useSelector((s) => s.lists[listId], eq);
    return h('i', null, `${listId}: ${items.join(',')}`);
  };

  test(`${tag}: bug 1a: a new listId with an equalityFn on length shows the new list`, async () => {
    const store = listsStore({ a: ['a1', 'a2'], b: ['b1', 'b2'] });
    let setId;
    const App = () => { const [id, s] = useState('a'); setId = s; return h(Panel, { listId: id, eq: sameLength }); };
    const { container } = await mount(h(Provider, { store }, h(App)));
    assert.equal(container.textContent, 'a: a1,a2');
    await act(async () => setId('b'));
    assert.equal(container.textContent, 'b: b1,b2', `the screen shows: ${container.textContent}`);
  });

  test(`${tag}: bug 1b: a new store in Provider with an equalityFn on length shows the new store's list`, async () => {
    const one = listsStore({ a: ['one-1', 'one-2'], b: [] });
    const two = listsStore({ a: ['two-1', 'two-2'], b: [] });
    let setStore;
    const App = () => { const [s, set] = useState(one); setStore = set; return h(Provider, { store: s }, h(Panel, { listId: 'a', eq: sameLength })); };
    const { container } = await mount(h(App));
    assert.equal(container.textContent, 'a: one-1,one-2');
    await act(async () => setStore(two));
    assert.equal(container.textContent, 'a: two-1,two-2', `the screen shows: ${container.textContent}`);
  });

  test(`${tag}: control: with the default equalityFn a new listId shows the new list`, async () => {
    const store = listsStore({ a: ['a1', 'a2'], b: ['b1', 'b2'] });
    let setId;
    const App = () => { const [id, s] = useState('a'); setId = s; return h(Panel, { listId: id }); };
    const { container } = await mount(h(Provider, { store }, h(App)));
    await act(async () => setId('b'));
    assert.equal(container.textContent, 'b: b1,b2');
  });

  test(`${tag}: control: same selector, lossy equalityFn: a push that changes the length shows`, async () => {
    const store = listsStore({ a: ['a1', 'a2'], b: [] });
    const App = () => h(Panel, { listId: 'a', eq: sameLength });
    const { container } = await mount(h(Provider, { store }, h(App)));
    await act(async () => { store.dispatch({ type: 'push', list: 'a', item: 'a3' }); });
    assert.equal(container.textContent, 'a: a1,a2,a3');
  });

  test(`${tag}: control: key={listId} remounts Panel, so the new list shows (a workaround)`, async () => {
    const store = listsStore({ a: ['a1', 'a2'], b: ['b1', 'b2'] });
    let setId;
    const App = () => { const [id, s] = useState('a'); setId = s; return h(Panel, { key: id, listId: id, eq: sameLength }); };
    const { container } = await mount(h(Provider, { store }, h(App)));
    await act(async () => setId('b'));
    assert.equal(container.textContent, 'b: b1,b2');
  });

  // ---- ReduxZombie.tla: a child whose selector reads a prop ----
  const itemsStore = () => createStore((s = { items: { 1: { name: 'one' }, 2: { name: 'two' } } }, a) => {
    if (a.type !== 'remove') return s;
    const items = { ...s.items };
    delete items[a.id];
    return { items };
  });
  const Item = ({ id }) => {
    const name = useSelector((s) => s.items[id].name);
    return h('i', null, `item ${id} ${name}`);
  };

  test(`${tag}: ReduxZombie list: a parent that selects removes the child before it renders with a stale id`, async () => {
    const store = itemsStore();
    const Parent = () => {
      const has1 = useSelector((s) => s.items[1] !== undefined);
      return has1 ? h(Item, { id: 1 }) : h('u', null, 'none');
    };
    const { container } = await mount(h(Boundary, null, h(Provider, { store }, h(Parent))));
    await act(async () => { store.dispatch({ type: 'remove', id: 1 }); });
    assert.equal(container.textContent, 'none');
  });

  test(`${tag}: ReduxZombie transition: setId in a transition and the removal in one click: React retries all lanes`, async () => {
    // The model (Mode = "transition") says the tree is removed. React does not: the sync render
    // throws in the selector, and React renders again with every pending lane, the transition too.
    const store = itemsStore();
    let setId;
    const App = () => { const [id, s] = useState(1); setId = s; return h(Item, { id }); };
    const { container } = await mount(h(Boundary, null, h(Provider, { store }, h(App))));
    await act(async () => {
      startTransition(() => setId(2));
      store.dispatch({ type: 'remove', id: 1 });
    });
    assert.equal(container.textContent, 'item 2 two');
  });

  test(`${tag}: control: the stale prop alone is a real crash (id stays 1, item 1 removed)`, async () => {
    const store = itemsStore();
    const App = () => h(Item, { id: 1 });
    const { container } = await mount(h(Boundary, null, h(Provider, { store }, h(App))));
    await act(async () => { store.dispatch({ type: 'remove', id: 1 }); });
    assert.match(container.textContent, /caught/);
  });

  // ---- ReduxSubscription.tla: the Subscription tree. These pass: no bug found. ----
  const counterStore = () => {
    const store = createStore((s = { n: 0 }, a) => a.type === 'inc' ? { n: s.n + 1 } : s);
    let live = 0;
    const subscribe = store.subscribe;
    store.subscribe = (fn) => { live++; const off = subscribe(fn); let done = false; return () => { if (!done) { done = true; live--; } off(); }; };
    store.subscribers = () => live;
    return store;
  };
  const Count = ({ onMount, mountIn }) => {
    const n = useSelector((s) => s.n);
    (mountIn === 'layout' ? useLayoutEffect : useEffect)(() => { if (onMount) onMount(); }, []);
    return h('i', null, `n=${n}`);
  };

  test(`${tag}: a dispatch in a layout or passive effect of a child on mount shows on screen`, async () => {
    for (const mountIn of ['layout', 'passive']) {
      const store = counterStore();
      const { container } = await mount(h(Provider, { store }, h(Count, { mountIn, onMount: () => store.dispatch({ type: 'inc' }) })));
      assert.equal(container.textContent, 'n=' + store.getState().n, mountIn);
      assert.equal(store.getState().n >= 1, true);
    }
  });

  test(`${tag}: a store change, an unmount and a swap of store leave one listener on the right store and none after`, async () => {
    const one = counterStore();
    const two = counterStore();
    let setStore, setShow;
    const App = () => {
      const [s, set] = useState(one); setStore = set;
      const [show, sh] = useState(true); setShow = sh;
      return h(Provider, { store: s }, show ? h(Count, null) : null);
    };
    const { container, root } = await mount(h(App));
    assert.equal(one.subscribers(), 1);
    await act(async () => { setStore(two); one.dispatch({ type: 'inc' }); two.dispatch({ type: 'inc' }); });
    assert.equal(container.textContent, 'n=1');
    assert.equal(one.subscribers() + two.subscribers(), 1);
    await act(async () => setShow(false));
    assert.equal(two.subscribers(), 1, 'Provider itself stays subscribed');
    await act(async () => root.unmount());
    assert.equal(one.subscribers() + two.subscribers(), 0, 'no listener after unmount');
    assert.doesNotThrow(() => { one.dispatch({ type: 'inc' }); two.dispatch({ type: 'inc' }); });
  });
}

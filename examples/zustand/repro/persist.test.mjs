// Replays the counterexamples of ../ZustandPersist.tla against zustand 5.1.1's
// published code. Run from react-18.3.1/ or react-19.3.1/:
//   node --test --test-force-exit ../persist.test.mjs
// Each test states what must hold; a failing test is a reproduced bug.
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'x.js'));
const { JSDOM } = require('jsdom');
const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = require('react');
const { createRoot } = require('react-dom/client');
const { create } = require('zustand');
const { persist, createJSONStorage } = require('zustand/middleware');
const { createElement: h, useState, useEffect, act, StrictMode } = React;
console.log(`react ${React.version}, zustand ${require('zustand/package.json').version}`);

// An asynchronous storage (AsyncStorage, localForage, IndexedDB). getItem
// reads the value when it is called and answers when the test says so.
function asyncStorage(initial) {
  const data = new Map(Object.entries(initial));
  const reads = [];
  return {
    data, reads,
    getItem(key) {
      const value = data.get(key) ?? null;
      return new Promise((resolve) => reads.push(() => resolve(value)));
    },
    setItem(key, value) { data.set(key, value); return Promise.resolve(); },
    removeItem(key) { data.delete(key); return Promise.resolve(); },
  };
}
const saved = JSON.stringify({ state: { a: 5, b: 7 }, version: 0 });

// A Next.js style page: skipHydration, and rehydrate() in an effect.
function setup() {
  const storage = asyncStorage({ page: saved });
  const useStore = create(persist(() => ({ a: 0, b: 0 }), {
    name: 'page',
    storage: createJSONStorage(() => storage),
    skipHydration: true,
  }));
  function Page() {
    const state = useStore((s) => s);
    const [ready, setReady] = useState(false);
    useEffect(() => {
      const off = useStore.persist.onFinishHydration(() => setReady(true));
      useStore.persist.rehydrate();
      return off;
    }, []);
    return h('button', { onClick: () => useStore.setState({ a: state.a + 1 }) },
      `${ready ? 'ready' : 'loading'} a=${state.a} b=${state.b}`);
  }
  const container = document.createElement('div');
  return { storage, useStore, container, Page };
}
const answerReads = async (storage) => {
  for (const answer of storage.reads.splice(0)) await act(async () => answer());
};

test('control: with no click, hydration shows the saved state', async () => {
  const { storage, container, Page } = setup();
  await act(() => createRoot(container).render(h(StrictMode, null, h(Page))));
  await answerReads(storage);
  assert.equal(container.textContent, 'ready a=5 b=7');
});

test('a click before the storage answers does not erase what was saved', async () => {
  const { storage, container, Page } = setup();
  await act(() => createRoot(container).render(h(StrictMode, null, h(Page))));
  assert.equal(container.textContent, 'loading a=0 b=0');
  await act(() => container.querySelector('button').click());   // setState({a: 1}) -> setItem
  await answerReads(storage);                                    // getItem answers with the old value
  const stored = JSON.parse(storage.data.get('page')).state;
  console.log('  screen:', container.textContent, '| storage:', JSON.stringify(stored));
  assert.equal(stored.b, 7, 'storage lost b, which the user never touched');
  assert.equal(container.textContent, `ready a=${stored.a} b=${stored.b}`, 'the screen and the storage disagree');
});

for (const [how, act2] of [
  ['clearStorage()', (useStore) => useStore.persist.clearStorage()],
  ['setOptions({ name })', (useStore) => useStore.persist.setOptions({ name: 'other' })],
]) {
  test(`${how} while hydrating still ends the loading state`, async () => {
    const { storage, useStore, container, Page } = setup();
    await act(() => createRoot(container).render(h(StrictMode, null, h(Page))));
    await act(async () => act2(useStore));
    await answerReads(storage);
    console.log('  screen:', container.textContent, '| hasHydrated():', useStore.persist.hasHydrated());
    assert.match(container.textContent, /^ready/);
  });
}

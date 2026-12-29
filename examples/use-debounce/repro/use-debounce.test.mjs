// Replays the counterexamples of ../UseDebounce.tla and ../UseDebounceActivity.tla
// on the published use-debounce 10.1.3, with real React and jsdom.
//   REACT=18 node --test --test-force-exit use-debounce.test.mjs
//   REACT=19 node --test --test-force-exit use-debounce.test.mjs
// Each test asserts what must hold, so a failing test is a bug that reproduced.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const major = process.env.REACT ?? '19';
const load = createRequire(join(dirname(fileURLToPath(import.meta.url)), `react-${major}`, 'package.json'));
const { JSDOM } = load('jsdom');
const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = load('react');
const { createRoot } = load('react-dom/client');
const { useDebouncedCallback, useDebounce } = load('use-debounce');
const { createElement: h, useEffect, useState, act, StrictMode } = React;

const WAIT = 100;
const mountTimers = (t) => t.mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1000 });

async function mount(element) {
  const container = document.createElement('div');
  const root = createRoot(container);
  await act(() => root.render(element));
  return { container, root };
}

// A component that saves on mount, as an autosave effect does, and shows its
// debounced function to the test.
function makeHost(calls, options, onMount = true) {
  const handle = {};
  function Host() {
    const save = useDebouncedCallback((v) => calls.push(v), WAIT, options);
    handle.save = save;
    useEffect(() => { if (onMount) save('m'); }, []);
    return null;
  }
  return { Host, handle };
}

for (const strict of [true, false]) {
  test(`flushOnExit does not run the callback while mounted (StrictMode ${strict}, React ${major})`, async (t) => {
    mountTimers(t);
    const calls = [];
    const { Host } = makeHost(calls, { flushOnExit: true });
    await mount(strict ? h(StrictMode, null, h(Host)) : h(Host));
    // Nothing waited, nothing unmounted, no flush(): the debounce is still waiting.
    assert.deepEqual(calls, [], 'persist() ran before the wait, with the component still mounted');
  });
}

test(`flushOnExit runs the pending callback on a real unmount (React ${major})`, async (t) => {
  mountTimers(t);
  const calls = [];
  const { Host } = makeHost(calls, { flushOnExit: true });
  const { root } = await mount(h(Host));
  await act(() => root.unmount());
  assert.deepEqual(calls, ['m']);
});

test(`in StrictMode the call runs twice for one save (React ${major})`, async (t) => {
  mountTimers(t);
  const calls = [];
  const { Host } = makeHost(calls, { flushOnExit: true });
  await mount(h(StrictMode, null, h(Host)));
  t.mock.timers.tick(WAIT);
  assert.deepEqual(calls, ['m'], 'one save() call per mount, so one persist()');
});

// <Activity> hides a tree and runs its effects' cleanups; showing it runs the setups.
const Activity = React.Activity;
test(
  `after Activity hides and shows a component, the debounced function still works (React ${major})`,
  { skip: Activity ? false : 'React 18 has no public Activity' },
  async (t) => {
    mountTimers(t);
    const calls = [];
    const { Host, handle } = makeHost(calls, {}, false);
    let setMode;
    function App() {
      const [mode, set] = useState('visible');
      setMode = set;
      return h(Activity, { mode }, h(Host));
    }
    await mount(h(App));
    handle.save('a');                       // a timer is pending
    await act(() => setMode('hidden'));     // cleanup: mounted = false
    t.mock.timers.tick(WAIT);               // the timer fires while hidden and returns early
    await act(() => setMode('visible'));    // setup: mounted = true
    handle.save('b');
    t.mock.timers.tick(10 * WAIT);
    assert.equal(handle.save.isPending(), false, 'isPending() is true with no timer running');
    assert.deepEqual(calls, ['b'], 'save("b") was never run');
  },
);

test(
  `after Activity hides and shows a component, useDebounce follows its value (React ${major})`,
  { skip: Activity ? false : 'React 18 has no public Activity' },
  async (t) => {
    mountTimers(t);
    let setMode, setValue;
    function Shown() {
      const [value] = useDebounce(useValueState(), WAIT);
      return h('output', null, value);
    }
    function useValueState() {
      const [v, set] = useState('a');
      setValue = set;
      return v;
    }
    function App() {
      const [mode, set] = useState('visible');
      setMode = set;
      return h(Activity, { mode }, h(Shown));
    }
    const { container } = await mount(h(App));
    await act(() => setValue('b'));          // a timer is pending
    await act(() => setMode('hidden'));
    t.mock.timers.tick(WAIT);                // fires while hidden
    await act(() => setMode('visible'));
    await act(() => setValue('c'));
    await act(() => t.mock.timers.tick(10 * WAIT));
    assert.equal(container.querySelector('output').textContent, 'c', 'the debounced value never caught up');
  },
);

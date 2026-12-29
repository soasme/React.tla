// Replays the counterexamples of ../Ahooks.tla on the published ahooks 3.11.0 in real React.
// A test PASSES when the bug is reproduced: it asserts the wrong behaviour. Tests named
// `control:` run the same steps without the cause and show the correct behaviour.
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  React, render, act, cleanup, screen, fireEvent, useRequest, clearCache,
  controlledService, sleep, flush, reactVersion, ahooksVersion,
} from './harness.mjs';

const h = React.createElement;
const modes = [false, true];
const wrap = (strict, el) => (strict ? h(React.StrictMode, null, el) : el);
const label = (strict, name) =>
  `[React ${reactVersion}, ahooks ${ahooksVersion}, StrictMode ${strict ? 'on' : 'off'}] ${name}`;
const text = (id) => screen.getByTestId(id).textContent;

function setup() { cleanup(); clearCache(); }

for (const strict of modes) {
  // Bug 1 (model: NoStuckLoading, FixStop). A call that stops because `ready` is false
  // still bumps Fetch.count, so the request in flight is discarded, and loading stays true.
  const Ready = ({ service, ready }) => {
    const { loading, data, run } = useRequest(service, { ready });
    return h('div', null,
      h('span', { 'data-testid': 'out' }, `loading=${loading} data=${data}`),
      h('button', { onClick: () => run() }, 'run'));
  };

  test(label(strict, 'a run() while ready is false discards the request in flight and leaves loading true'), async () => {
    setup();
    const { service, calls } = controlledService();
    const view = render(wrap(strict, h(Ready, { service, ready: true })));
    await flush();
    assert.equal(text('out'), 'loading=true data=undefined');
    view.rerender(wrap(strict, h(Ready, { service, ready: false })));
    await flush();
    fireEvent.click(screen.getByText('run'));
    await flush();
    for (const c of calls) await act(async () => c.resolve('answer'));
    await flush();
    const callsAfter = calls.length;
    await sleep(50);
    assert.equal(calls.length, callsAfter, 'no request was made while not ready');
    assert.equal(text('out'), 'loading=true data=undefined', 'BUG: spinner forever, the answer was dropped');
  });

  test(label(strict, 'control: without the run() the answer is shown and loading is false'), async () => {
    setup();
    const { service, calls } = controlledService();
    const view = render(wrap(strict, h(Ready, { service, ready: true })));
    await flush();
    view.rerender(wrap(strict, h(Ready, { service, ready: false })));
    await flush();
    for (const c of calls) await act(async () => c.resolve('answer'));
    await flush();
    assert.equal(text('out'), 'loading=false data=answer');
  });
}

for (const strict of modes) {
  // Bug 2 (model: PollingAlive, FixReturn). A run answered by fresh cache returns
  // before onFinally, and polling schedules its next run in onFinally.
  const Poll = ({ service, cacheKey }) => {
    const { data } = useRequest(service, { pollingInterval: 100, cacheKey, staleTime: cacheKey ? 250 : 0 });
    return h('span', { 'data-testid': 'out' }, `data=${data}`);
  };
  const counting = () => { const s = { n: 0 }; s.service = async () => `v${++s.n}`; return s; };

  test(label(strict, 'polling with a staleTime longer than the interval stops for good'), async () => {
    setup();
    const s = counting();
    render(wrap(strict, h(Poll, { service: s.service, cacheKey: 'poll-1' })));
    await sleep(60);
    const first = s.n;
    await sleep(900); // the data went stale at 250 ms; polling should have fetched again
    assert.equal(s.n, first, 'BUG: no request after the first one, polling is dead');
    assert.equal(text('out'), `data=v${first}`);
  });

  test(label(strict, 'control: without cacheKey polling goes on'), async () => {
    setup();
    const s = counting();
    render(wrap(strict, h(Poll, { service: s.service, cacheKey: undefined })));
    await sleep(900);
    assert.ok(s.n >= 4, `requests: ${s.n}`);
  });
}

for (const strict of modes) {
  // Bug 3 (model: NoStuckLoading with loadingDelay and cache, FixReturn). The loadingDelay
  // timer of a run answered by fresh cache is never cleared, and then sets loading true.
  const Delay = ({ service, cacheKey }) => {
    const { loading, data, run } = useRequest(service, { loadingDelay: 100, cacheKey, staleTime: cacheKey ? -1 : 0 });
    return h('div', null,
      h('span', { 'data-testid': 'out' }, `loading=${loading} data=${data}`),
      h('button', { onClick: () => run() }, 'run'));
  };

  test(label(strict, 'loadingDelay with fresh cache: run() leaves loading true with no request in flight'), async () => {
    setup();
    let n = 0;
    const service = async () => `v${++n}`;
    render(wrap(strict, h(Delay, { service, cacheKey: 'delay-1' })));
    await sleep(30);
    assert.equal(text('out').startsWith('loading=false data=v'), true);
    const before = n;
    fireEvent.click(screen.getByText('run'));
    await sleep(300);
    assert.equal(n, before, 'the cache was fresh: no request');
    assert.match(text('out'), /^loading=true /, 'BUG: loading true with nothing in flight');
  });

  test(label(strict, 'control: without cacheKey run() ends with loading false'), async () => {
    setup();
    let n = 0;
    const service = async () => `v${++n}`;
    render(wrap(strict, h(Delay, { service, cacheKey: undefined })));
    await sleep(30);
    fireEvent.click(screen.getByText('run'));
    await sleep(300);
    assert.match(text('out'), /^loading=false /);
  });
}

// Bugs 4 and 5 (model: Subscribed, FixUnsub). The cache plugin's unsubscribe is
// listeners.splice(listeners.indexOf(fn), 1). Called when the function is not in the
// list, indexOf is -1 and splice(-1, 1) removes the last listener: another hook's.
function Shared({ id, handle }) {
  const r = useRequest(async () => 'loaded', { cacheKey: 'shared' });
  if (handle) handle.mutate = r.mutate;
  return h('span', { 'data-testid': id }, `${r.data}`);
}

test(label(false, 'mutate of an unmounted hook unsubscribes another hook from the cache'), async () => {
  setup();
  const a = {}, c = {};
  const App = ({ showA, showC }) => h(React.Fragment, null,
    showA ? h(Shared, { id: 'a', handle: a }) : null,
    h(Shared, { id: 'b' }),
    showC ? h(Shared, { id: 'c', handle: c }) : null);
  const view = render(h(App, { showA: true, showC: false }));
  await sleep(30);
  view.rerender(h(App, { showA: false, showC: false }));   // A unmounts, B stays
  await flush();
  await act(async () => a.mutate('late'));                  // a callback A kept (a timer, a store)
  view.rerender(h(App, { showA: false, showC: true }));
  await flush();
  await act(async () => c.mutate('from C'));
  assert.equal(text('c'), 'from C');
  assert.equal(text('b'), 'loaded', 'BUG: B, mounted all along on the same cacheKey, no longer hears the cache');
});

test(label(false, 'control: without the late mutate B hears the cache'), async () => {
  setup();
  const a = {}, c = {};
  const App = ({ showA, showC }) => h(React.Fragment, null,
    showA ? h(Shared, { id: 'a', handle: a }) : null,
    h(Shared, { id: 'b' }),
    showC ? h(Shared, { id: 'c', handle: c }) : null);
  const view = render(h(App, { showA: true, showC: false }));
  await sleep(30);
  view.rerender(h(App, { showA: false, showC: false }));
  await flush();
  view.rerender(h(App, { showA: false, showC: true }));
  await flush();
  await act(async () => c.mutate('from C'));
  assert.equal(text('b'), 'from C');
});

for (const strict of modes) {
  test(label(strict, strict ? 'two hooks on one cacheKey stop sharing updates (StrictMode)' : 'control: two hooks on one cacheKey share updates'), async () => {
    setup();
    const a = {}, b = {};
    const el = h(React.Fragment, null, h(Shared, { id: 'a', handle: a }), h(Shared, { id: 'b', handle: b }));
    render(wrap(strict, el));
    await sleep(30);
    assert.equal(`${text('a')} ${text('b')}`, 'loaded loaded');
    await act(async () => a.mutate('from A'));
    if (strict) assert.equal(`${text('a')} | ${text('b')}`, 'from A | loaded', 'BUG: B did not hear the update of A');
    else assert.equal(`${text('a')} | ${text('b')}`, 'from A | from A');
    await act(async () => b.mutate('from B'));
    if (strict) assert.equal(`${text('a')} | ${text('b')}`, 'from A | from B', 'BUG: A did not hear the update of B');
    else assert.equal(`${text('a')} | ${text('b')}`, 'from B | from B');
  });
}

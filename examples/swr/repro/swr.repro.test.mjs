// Replays the counterexamples of ../Swr.tla against the published swr package
// (node_modules/swr, 2.5.1) in real React. Run it from react-18/ or react-19/:
//   node --test --test-force-exit --test-timeout=60000 ../swr.repro.test.mjs
// Each test is run with and without <StrictMode>. A test PASSES when the bug
// is reproduced, and its name says what is wrong, so the suite is green while
// the bug is there and goes red when swr fixes it.
import test from 'node:test';
import assert from 'node:assert/strict';
import { React, render, act, cleanup, useSWR, SWRConfig, useSWRConfig, reactVersion, swrVersion } from './harness.mjs';

const h = React.createElement;
const tick = () => act(async () => { await new Promise((r) => setTimeout(r, 5)); });

// A fetcher whose every request waits until the test settles it.
function network() {
  const requests = [];
  const fetcher = (key) => new Promise((resolve, reject) => requests.push({ key, resolve, reject }));
  return { fetcher, requests };
}

// swr's default cache is shared by the whole process, so each test uses a key of its own.
let counter = 0;
const freshKey = () => `/todos-${++counter}`;

// Renders `children`. Retrying is off, because the model has no retry (see the README).
function mount(children, strict, config = {}) {
  const cache = null;
  const tree = (kids) => {
    const root = h(SWRConfig, { value: { shouldRetryOnError: false, ...config } }, kids);
    return strict ? h(React.StrictMode, null, root) : root;
  };
  const view = render(tree(children));
  return { cache, view, rerender: (kids) => view.rerender(tree(kids)) };
}

const screenOf = (node) => node.textContent;

for (const strict of [false, true]) {
  const tag = `React ${reactVersion}, swr ${swrVersion}, StrictMode ${strict ? 'on' : 'off'}`;

  // Counterexample of ErrorIsCurrent: the request that was started first
  // fails after a newer one has succeeded.
  test(`[${tag}] a failure of a replaced request shows as the error of newer data`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let api;
    const errors = [];
    function Todo() {
      api = useSWR(KEY, fetcher, { onError: (e) => errors.push(e.message) });
      return h('p', null, `data=${api.data} error=${api.error?.message ?? 'none'}`);
    }
    const { view } = mount(h(Todo), strict);
    await tick();
    const first = requests.length - 1;                 // the mount request (one, also in StrictMode)
    await act(async () => { api.mutate(); });          // mutate(): a request that is not deduped
    assert.equal(requests.length, first + 2);
    await act(async () => requests[first + 1].resolve('fresh'));
    await tick();
    assert.equal(screenOf(view.container), 'data=fresh error=none');
    await act(async () => requests[first].reject(new Error('timeout')));   // the old one fails
    await tick();
    // The newer request succeeded, so no error should show.
    assert.equal(screenOf(view.container), 'data=fresh error=timeout', 'bug reproduced: stale error shown');
    assert.deepEqual(errors, ['timeout'], 'onError ran for a request swr had already replaced');
  });

  // Counterexample of NoStuckSpinner: mutate() while another hook of the same
  // key, mounted first, has no fetcher.
  test(`[${tag}] mutate() with a fetcherless hook mounted first drops the request in flight`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let api;
    function Reader() { useSWR(KEY); return null; }          // useSWR(key) without a fetcher
    function Todo() {
      api = useSWR(KEY, fetcher);
      return h('p', null, `data=${api.data} loading=${api.isLoading} validating=${api.isValidating}`);
    }
    const { view } = mount([h(Reader, { key: 'r' }), h(Todo, { key: 't' })], strict);
    await tick();
    assert.equal(requests.length, 1);
    await act(async () => { api.mutate(); });                      // asks the Reader, which cannot fetch
    assert.equal(requests.length, 1, 'no new request was started');
    await act(async () => requests[0].resolve('server data'));     // the answer arrives
    await tick();
    await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
    assert.equal(requests.length, 1);
    assert.equal(screenOf(view.container), 'data=undefined loading=true validating=true',
      'bug reproduced: the answer was thrown away and the hook loads for ever');
  });

  // The same cause with an optimistic update that is rolled back (the other
  // counterexample of the model, with the load still in flight).
  test(`[${tag}] a rolled back optimistic update leaves the cache empty when a fetcherless hook is first`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let api;
    function Reader() { useSWR(KEY); return null; }
    function Todo() {
      api = useSWR(KEY, fetcher);
      return h('p', null, `data=${api.data} loading=${api.isLoading} validating=${api.isValidating}`);
    }
    const { view } = mount([h(Reader, { key: 'r' }), h(Todo, { key: 't' })], strict);
    await tick();
    let rejectWrite;
    const write = new Promise((_, reject) => { rejectWrite = reject; });
    let settled;
    await act(async () => {
      settled = api.mutate(write, { optimisticData: 'optimistic', rollbackOnError: true, throwOnError: false });
    });
    await act(async () => requests[0].resolve('server data'));    // discarded: a mutation is running
    await tick();
    await act(async () => { rejectWrite(new Error('write failed')); await settled; });
    await tick();
    await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
    assert.equal(requests.length, 1, 'no revalidation after the rollback');
    assert.equal(screenOf(view.container), 'data=undefined loading=false validating=false',
      'bug reproduced: empty, not loading, nothing in flight');
  });

  // Counterexample of ShowsServerData: two overlapping optimistic updates, the
  // first confirmed by the server, the second failing. mutate() asks the
  // fetcherless hook, so nothing reloads, and the optimistic value of the first
  // update stays on screen in place of what the server has.
  test(`[${tag}] after a failed second optimistic update the hook keeps a value the server never had`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let api;
    function Reader() { useSWR(KEY); return null; }
    function Todo() {
      api = useSWR(KEY, fetcher);
      return h('p', null, `data=${api.data}`);
    }
    const { view } = mount([h(Reader, { key: 'r' }), h(Todo, { key: 't' })], strict);
    await tick();
    let ok, fail;
    const first = new Promise((resolve) => { ok = resolve; });
    const second = new Promise((_, reject) => { fail = reject; });
    let p1, p2;
    await act(async () => { p1 = api.mutate(first, { optimisticData: 'optimistic 1', revalidate: true }); });
    await act(async () => {
      p2 = api.mutate(second, { optimisticData: 'optimistic 2', rollbackOnError: true, throwOnError: false });
    });
    await act(async () => requests[0].resolve('loaded'));                  // dropped: mutations are running
    await act(async () => { ok('confirmed by the server'); await p1; });   // superseded: not written
    await act(async () => { fail(new Error('write failed')); await p2; }); // rolls back
    await tick();
    await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
    assert.equal(requests.length, 1, 'nothing was reloaded');
    assert.equal(screenOf(view.container), 'data=optimistic 1',
      'bug reproduced: the cache holds the first optimistic value, the server holds "confirmed by the server"');
  });

  // Counterexample of NotEmpty: clear the cache the documented way, then show
  // the page again within dedupingInterval of the last request.
  test(`[${tag}] a hook mounted within dedupingInterval of a cache clear never fetches`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let clear;
    function Todo() {
      const r = useSWR(KEY, fetcher);
      return h('p', null, `data=${r.data} loading=${r.isLoading}`);
    }
    function Page({ open }) {
      clear = useSWRConfig().mutate;
      return open ? h(Todo) : h('p', null, 'login');
    }
    const { view, rerender } = mount(h(Page, { open: true }), strict);
    await tick();
    await act(async () => requests[requests.length - 1].resolve('user data'));
    await tick();
    assert.equal(screenOf(view.container), 'data=user data loading=false');
    const before = requests.length;
    rerender(h(Page, { open: false }));                              // log out: leave the page
    await tick();
    await act(async () => { await clear(() => true, undefined, { revalidate: false }); });   // documented cache clear
    rerender(h(Page, { open: true }));                               // sign in again, 2 s have not passed
    await tick();
    await act(async () => { await new Promise((r) => setTimeout(r, 50)); });
    assert.equal(requests.length, before, 'bug reproduced: the new mount started no request');
    assert.equal(screenOf(view.container), 'data=undefined loading=false');
  });

  // Controls: the same steps without the cause, so the tests above are not vacuous.
  test(`[${tag}] control: without the fetcherless hook mutate() starts a request`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let api;
    function Todo() {
      api = useSWR(KEY, fetcher);
      return h('p', null, `data=${api.data} loading=${api.isLoading}`);
    }
    const { view } = mount(h(Todo), strict);
    await tick();
    await act(async () => { api.mutate(); });
    assert.equal(requests.length, 2);
    await act(async () => requests[1].resolve('server data'));
    await tick();
    assert.equal(screenOf(view.container), 'data=server data loading=false');
  });

  test(`[${tag}] control: a hook mounted after dedupingInterval fetches again`, async () => {
    cleanup();
    const KEY = freshKey();
    const { fetcher, requests } = network();
    let clear;
    function Todo() { const r = useSWR(KEY, fetcher); return h('p', null, `data=${r.data}`); }
    function Page({ open }) { clear = useSWRConfig().mutate; return open ? h(Todo) : h('p', null, 'login'); }
    const { rerender } = mount(h(Page, { open: true }), strict, { dedupingInterval: 20 });
    await tick();
    await act(async () => requests[requests.length - 1].resolve('user data'));
    await tick();
    const before = requests.length;
    rerender(h(Page, { open: false }));
    await act(async () => { await clear(() => true, undefined, { revalidate: false }); });
    await act(async () => { await new Promise((r) => setTimeout(r, 60)); });   // the window is over
    rerender(h(Page, { open: true }));
    await tick();
    assert.equal(requests.length, before + 1);
  });
}

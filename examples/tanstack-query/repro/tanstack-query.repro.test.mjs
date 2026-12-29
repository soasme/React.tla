// Replays the counterexamples of ../TanstackQuery.tla against the published
// @tanstack/react-query package (node_modules, 5.109.0) in real React. Run it
// from react-18/ or react-19/:
//   node --test --test-force-exit --test-timeout=60000 ../tanstack-query.repro.test.mjs
// Each test is run with and without <StrictMode>. A test PASSES when the bug
// is reproduced, and its name says what is wrong, so the suite is green while
// the bug is there and goes red when TanStack Query fixes it. The tests named
// `control:` run the same steps without the cause and show the correct behaviour.
import test from 'node:test';
import assert from 'node:assert/strict';
import { React, render, act, cleanup, tq, tick, reactVersion, tqVersion } from './harness.mjs';

const h = React.createElement;
const { QueryClient, QueryClientProvider, useQuery } = tq;

// The server holds a number. Every queryFn call answers with the number it held when it was
// made, and waits until the test settles it, so the test controls the order of answers.
function backend() {
  const server = { value: 1 };
  const calls = [];
  const queryFn = () => {
    const seen = server.value;
    return new Promise((resolve, reject) => calls.push({ seen, resolve: () => resolve(seen), reject }));
  };
  return { server, calls, queryFn };
}

// Renders a page with one `useQuery(options)`, `show` toggles it, as a parent that unmounts it.
function page(client, options, strict) {
  const state = { api: null };
  function Todos() {
    state.api = useQuery(options);
    const { data, error, isFetching } = state.api;
    return h('p', null, `data=${data} error=${error?.message ?? 'none'} fetching=${isFetching}`);
  }
  const tree = (on) => {
    const root = h(QueryClientProvider, { client }, on ? h(Todos) : null);
    return strict ? h(React.StrictMode, null, root) : root;
  };
  const view = render(tree(true));
  return { state, view, show: (on) => view.rerender(tree(on)) };
}
const screen = (view) => view.container.textContent;

for (const strict of [false, true]) {
  const tag = `React ${reactVersion}, @tanstack/react-query ${tqVersion}, StrictMode ${strict ? 'on' : 'off'}`;

  // Counterexample of InvalidationKept, observer attached: invalidateQueries() while
  // the first fetch of the query runs does not restart it (there is no data to cancel
  // and keep showing), and the answer of the old fetch clears isInvalidated.
  test(`[${tag}] invalidateQueries during the first fetch is forgotten: the page keeps data from before it`, async () => {
    cleanup();
    const client = new QueryClient();
    const { server, calls, queryFn } = backend();
    const key = ['todos'];
    const { view } = page(client, { queryKey: key, queryFn }, strict);
    await tick();
    assert.equal(calls.length, 1);
    server.value = 2;                                              // a mutation succeeded ...
    await act(async () => { client.invalidateQueries({ queryKey: key }); });   // ... and its onSuccess invalidates
    assert.equal(calls.length, 1, 'no new request: invalidate joined the one in flight');
    await act(async () => calls[0].resolve());                      // the old request answers, with 1
    await tick();
    assert.equal(screen(view), 'data=1 error=none fetching=false');
    assert.equal(client.getQueryState(key).isInvalidated, false, 'the invalidation is gone');
    assert.equal(calls.length, 1, 'and nothing refetches; the server holds 2');
  });

  test(`[${tag}] control: invalidateQueries during a refetch restarts it and shows the server's data`, async () => {
    cleanup();
    const client = new QueryClient();
    const { server, calls, queryFn } = backend();
    const key = ['todos'];
    const { view, state } = page(client, { queryKey: key, queryFn }, strict);
    await tick();
    await act(async () => calls[0].resolve());
    await tick();
    await act(async () => { state.api.refetch(); });
    assert.equal(calls.length, 2);
    server.value = 2;
    await act(async () => { client.invalidateQueries({ queryKey: key }); });
    assert.equal(calls.length, 3, 'the refetch in flight was cancelled and restarted');
    await act(async () => calls[2].resolve());
    await tick();
    assert.equal(screen(view), 'data=2 error=none fetching=false');
  });

  // Counterexample of InvalidationKept, observer gone: the page unmounts while the
  // fetch runs, a mutation invalidates the query (nothing to refetch: no active
  // observer) and the old fetch clears isInvalidated when it ends.
  test(`[${tag}] invalidateQueries while the page is unmounted and a fetch runs is forgotten: a later mount shows old data`, async () => {
    cleanup();
    const client = new QueryClient();
    const { server, calls, queryFn } = backend();
    const key = ['todos'];
    const options = { queryKey: key, queryFn, staleTime: Infinity };
    const { view, show } = page(client, options, strict);
    await tick();
    assert.equal(calls.length, 1);
    show(false);                                                    // the user leaves the page
    server.value = 2;                                               // a mutation elsewhere
    await act(async () => { client.invalidateQueries({ queryKey: key }); });
    assert.equal(client.getQueryState(key).isInvalidated, true);
    await act(async () => calls[0].resolve());                      // the fetch that began before it ends
    await tick();
    assert.equal(client.getQueryState(key).isInvalidated, false, 'the invalidation is gone');
    show(true);                                                     // the user comes back
    await tick();
    assert.equal(calls.length, 1, 'fresh by staleTime: no request');
    assert.equal(screen(view), 'data=1 error=none fetching=false', 'the server holds 2');
  });

  test(`[${tag}] control: invalidateQueries while the page is unmounted after the fetch ended makes a later mount refetch`, async () => {
    cleanup();
    const client = new QueryClient();
    const { server, calls, queryFn } = backend();
    const key = ['todos'];
    const { view, show } = page(client, { queryKey: key, queryFn, staleTime: Infinity }, strict);
    await tick();
    await act(async () => calls[0].resolve());
    await tick();
    show(false);
    server.value = 2;
    await act(async () => { client.invalidateQueries({ queryKey: key }); });
    show(true);
    await tick();
    assert.equal(calls.length, 2);
    await act(async () => calls[1].resolve());
    await tick();
    assert.equal(screen(view), 'data=2 error=none fetching=false');
  });

  // Counterexample of NoLostRetry: unmounting during the retry delay of a refetch
  // calls cancelRetry(). A mount that does not fetch (the data is fresh) never calls
  // continueRetry(), so the retry becomes an error on the page.
  test(`[${tag}] an unmount in the retry delay of a refetch cancels the retry for a page that mounts again`, async () => {
    cleanup();
    const client = new QueryClient();
    let n = 0;
    const queryFn = async () => { n++; if (n === 2) throw new Error('boom'); return `v${n}`; };
    const options = { queryKey: ['todos'], queryFn, staleTime: Infinity, retry: 1, retryDelay: 100 };
    const { view, state, show } = page(client, options, strict);
    await tick(20);
    assert.equal(screen(view), 'data=v1 error=none fetching=false');
    await act(async () => { state.api.refetch(); });
    await tick(20);                                                  // call 2 failed; the retry waits 100 ms
    assert.equal(n, 2);
    show(false);
    show(true);                                                      // the data is fresh: no fetch on mount
    await tick(300);
    assert.equal(n, 2, 'the retry never ran');
    assert.equal(screen(view), 'data=v1 error=boom fetching=false');
  });

  // The trace of the model: the unmount comes while the queryFn of the refetch runs,
  // the page mounts again (no fetch, the data is fresh), and then the queryFn fails.
  test(`[${tag}] a refetch that fails after an unmount and a mount without fetch is not retried`, async () => {
    cleanup();
    const client = new QueryClient();
    const { calls, queryFn } = backend();
    const options = { queryKey: ['todos'], queryFn, staleTime: Infinity, retry: 1, retryDelay: 20 };
    const { view, state, show } = page(client, options, strict);
    await tick();
    await act(async () => calls[0].resolve());
    await tick();
    await act(async () => { state.api.refetch(); });
    assert.equal(calls.length, 2);
    show(false);
    show(true);                                                      // fresh data: no fetch on mount
    await tick();
    assert.equal(calls.length, 2);
    await act(async () => calls[1].reject(new Error('boom')));
    await tick(100);
    assert.equal(calls.length, 2, 'no retry call');
    assert.equal(screen(view), 'data=1 error=boom fetching=false');
  });

  test(`[${tag}] control: the same failure without the unmount is retried`, async () => {
    cleanup();
    const client = new QueryClient();
    const { calls, queryFn } = backend();
    const options = { queryKey: ['todos'], queryFn, staleTime: Infinity, retry: 1, retryDelay: 20 };
    const { view, state } = page(client, options, strict);
    await tick();
    await act(async () => calls[0].resolve());
    await tick();
    await act(async () => { state.api.refetch(); });
    await act(async () => calls[1].reject(new Error('boom')));
    await tick(100);
    assert.equal(calls.length, 3, 'the retry call');
    await act(async () => calls[2].resolve());
    await tick();
    assert.equal(screen(view), 'data=1 error=none fetching=false');
  });

  test(`[${tag}] control: without the unmount the same retry runs and succeeds`, async () => {
    cleanup();
    const client = new QueryClient();
    let n = 0;
    const queryFn = async () => { n++; if (n === 2) throw new Error('boom'); return `v${n}`; };
    const options = { queryKey: ['todos'], queryFn, staleTime: Infinity, retry: 1, retryDelay: 100 };
    const { view, state } = page(client, options, strict);
    await tick(20);
    await act(async () => { state.api.refetch(); });
    await tick(300);
    assert.equal(n, 3);
    assert.equal(screen(view), 'data=v3 error=none fetching=false');
  });
}

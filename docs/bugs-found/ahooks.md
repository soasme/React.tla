# ahooks 3.11.0

**Project:** [alibaba/hooks](https://github.com/alibaba/hooks), tag `v3.11.0`, commit `a0c33c21caefda40753fe4b3cbb3b1efbabd1a79` (the latest release tag). Read only; nothing was posted to the project. Upstream status was looked up on 2026-12-29 with the search API, and `master` at `23a2d00ebed551ee90c61feb886be288982e7f2f` (2026-12-28, 5,000 lines ahead of the tag, not released) was read and built to see what is already fixed.

**Result:** 5 bugs in `useRequest` of the release, all reproduced with the published `ahooks@3.11.0` in real React 18.3.1 and 19.3.1 (bug 5 in StrictMode only). Three of them (1, 4, 5) no longer reproduce on `master`; two (2, 3) still do. One has an open fix pull request, one is fixed on `master`, and the rest are not reported in this form.

Model and tests: [`examples/ahooks/`](../../examples/ahooks/). Models by React.tla 0.2.0 with Manyan 0.38.0 and 0.38.1 (same results).

## What was modelled

`useRequest` from `packages/hooks/src/useRequest/src` (lines are those of the tag):

- the `Fetch` class: `runAsync` up to its `await` (`count`, `onBefore` merging, `stopNow`, `returnNow`, loading), the answer and the failure (the `count` check that drops a superseded answer, the plugins' `onSuccess`, `onError`, `onFinally`), `cancel`, `mutate`, `refresh`, and the unmount (`useUnmount` runs `cancel`);
- the plugins `useAutoRunPlugin` (`ready`, the `[ready]` effect), `useLoadingDelayPlugin`, `usePollingPlugin` (without `pollingWhenHidden` and the error count), `useRetryPlugin` (`retryCount` 1, exponential back-off as one timer), `useCachePlugin` (`cacheKey`, `staleTime`, `cacheTime` as an event that drops the entry, the listener list of `cacheSubscribe.ts`, and the resubscription in `onSuccess` and `onMutate`);
- a second hook on the same `cacheKey` (`HasPeer`), which stays mounted when the first is unmounted;
- requests that answer or fail in any order; timers (loading delay, poll, retry) as tasks with an id, cleared by the code that clears them.

Each case of `Do` in `Ahooks.tla` names the source line it stands for. The `Fetch` object lives in a ref and every `setState` of it re-renders, so it is in the world and the invariants read it directly.

## Invariants

Checked when React is idle (`Quiescent`), for a mounted hook:

| invariant | in words |
|---|---|
| `NoStuckLoading` | `loading` is false when the hook has no request and no loading-delay timer in flight |
| `PollingAlive` | with `pollingInterval`, a mounted, `ready` hook the user has not cancelled has a request, a poll timer or a retry timer in flight |
| `NoTimerAfterUnmount` | no poll, retry or loading-delay timer is live for a hook that is not mounted |
| `Subscribed` | with `cacheKey`, a mounted hook with nothing in flight is in the cache's listener list |

Each is violated by the model of the unfixed code (below), so none is vacuous.

## Runs

Bounds: up to 3 events, 4 mounts of each component, 8 tasks in flight, 10 timers started in all (`Bounded(4, 8) /\ world.tid <= 10`); one key. All combinations of React 18 and 19, StrictMode on and off were run (`examples/ahooks/run-all.sh`); the React version made no difference to any result, as the model uses nothing that differs. Exit 12 is violated.

| invariant, plugins | StrictMode off | StrictMode on |
|---|---|---|
| `NoStuckLoading`, no plugin | violated (bug 1) | violated (bug 1) |
| `PollingAlive`, polling and cache | violated (bug 2) | violated (bug 2) |
| `NoStuckLoading`, loading delay and cache, bug 1 fixed | violated (bug 3) | violated (bug 3) |
| `Subscribed`, cache, two hooks, bug 5 fixed | violated (bug 4) | violated (bug 4) |
| `Subscribed`, cache, two hooks, bug 4 fixed | holds | violated (bug 5) |

With the fixes switched on (`FixStop`, `FixReturn`, `FixUnsub`, `FixResub`) all of these hold, and so do `PollingAlive` with polling alone, `NoStuckLoading` with loading delay, cache and retry, and `NoTimerAfterUnmount` with all four plugins and two hooks (291,515 states, StrictMode off; one hook with StrictMode on). Without the cache, `PollingAlive` holds (19,775 states, 39,582 with StrictMode). Exact counts are in the output of `run-all.sh`.

## Bugs

### 1. A `run()` while `ready` is false drops the request in flight and leaves `loading` true

*Invariant `NoStuckLoading`. Severity: **medium** (a spinner that never ends and an answer that is dropped; heals at the next run that is ready).*

Counterexample, in React terms:

1. `useRequest(service, { ready })` mounts with `ready` true; request 1 starts (`loading` true).
2. The page sets `ready` to false (the common `ready: !!id, refreshDeps: [id]` pattern: the id is cleared).
3. Something calls `run()` or `refresh()`: here a button, in real apps the `refreshDeps` effect. `Fetch.runAsync` adds 1 to `count` first (`Fetch.ts:47`), and only then asks the plugins; `useAutoRunPlugin` answers `stopNow` (`useAutoRunPlugin.ts:36-38`) and `runAsync` returns (`Fetch.ts:57-59`) without touching `loading`.
4. Request 1 answers. `currentCount !== this.count` (`Fetch.ts:84-86`): it is treated as superseded and dropped.

Nothing is in flight, `loading` is true, `data` is undefined.

Real React, test `a run() while ready is false discards the request in flight and leaves loading true`: the screen is `loading=true data=undefined` after the answer, and no request was made. Passes on React 18.3.1 and 19.3.1, StrictMode on and off. Control: without the `run()` the answer shows (`loading=false data=answer`).

```sh
cd examples/ahooks/repro && npm run install:all && npm test
```

Upstream: **reported and fixed on `master`, not released.** Issue [alibaba/hooks#3004](https://github.com/alibaba/hooks/issues/3004) (closed 2026-12-27) describes the `refreshDeps` path with exactly this symptom. Merged pull request [#3074](https://github.com/alibaba/hooks/pull/3074) "fix: avoid refreshing useRequest while not ready" (2026-12-27) stops the `refreshDeps` effect when not ready; open pull request [#3005](https://github.com/alibaba/hooks/pull/3005) "do not cancel the in-flight request when ready skips a run" fixes the cause. On `master` `Fetch.ts` adds to `count` after the `stopNow` check, and the test above, which goes through `run()`, no longer reproduces. Model fix: `stopNow` does not add to `count` (`FixStop`).

### 2. Polling stops for good when a fresh cache answers one of its runs

*Invariant `PollingAlive`. Severity: **medium** (a silent stop: the data goes stale and nothing refreshes it; needs `cacheKey` with `staleTime` longer than `pollingInterval`, or `-1`).*

1. `useRequest(service, { pollingInterval: 100, cacheKey, staleTime: 250 })`. Request 1 answers; `usePollingPlugin`'s `onFinally` starts a 100 ms timer (`usePollingPlugin.ts:42-55`).
2. The timer fires `refresh()`. `onBefore` of the polling plugin clears its timer (`:33-35`); the cache plugin finds fresh data and answers `returnNow` (`useCachePlugin.ts:78-85`).
3. `runAsync` returns at `Fetch.ts:68-70`, before any `onSuccess` or `onFinally`. The only code that starts the next poll timer is that `onFinally`.

No timer, no request: polling is over, also after the 250 ms of freshness have passed.

Real React, test `polling with a staleTime longer than the interval stops for good`: one request in 900 ms where the control (no `cacheKey`) makes four or more. Passes on React 18.3.1 and 19.3.1, StrictMode on and off.

Upstream: **open pull request [alibaba/hooks#2568](https://github.com/alibaba/hooks/pull/2568)** "fix: useRequest pollingInterval invalid after staleTime is enabled" (opened 2024-06-13, fixes issue #2505). Still reproduces on `master`. Model fix: a run answered from the cache also runs `onFinally` (`FixReturn`).

### 3. The loading-delay timer of a run answered by a fresh cache is never cleared

*Invariant `NoStuckLoading`, with `loadingDelay` and `cacheKey`. Severity: **medium** (a spinner with no request, until the next run).*

1. `useRequest(service, { loadingDelay: 100, cacheKey, staleTime: -1 })`; the first request answered, `loading` false, the cache is fresh.
2. `run()` (or a `refresh`, a poll): `useLoadingDelayPlugin` returns `loading: false` and starts a 100 ms timer (`useLoadingDelayPlugin.ts:18-30`). The cache plugin answers `returnNow` and `runAsync` returns (`Fetch.ts:68-70`). The timer is cleared only in `onFinally` and `onCancel` (`:36-41`); neither runs.
3. After 100 ms the timer calls `setState({ loading: true })`.

Nothing is in flight and `loading` is true.

Real React, test `loadingDelay with fresh cache: run() leaves loading true with no request in flight`: `loading=true` after 300 ms, one service call in all. Passes on React 18.3.1 and 19.3.1, StrictMode on and off. Control without `cacheKey`: `loading=false`.

Upstream: **not reported in this form.** Related, not the same: issue [alibaba/hooks#2142](https://github.com/alibaba/hooks/issues/2142) "useRequest中的 staleTime与loadingDelay" (closed as not planned 2026-05-19) is about `loading` with a fresh `staleTime`. Still reproduces on `master`. Same root cause as bug 2 (the early return before `onFinally`); model fix `FixReturn`.

### 4. A second `unsubscribe` removes another hook's listener from the cache

*Invariant `Subscribed`. Severity: **low** (needs a `mutate` of a hook that is already unmounted; the other hook shows old data for the key until its next successful request).*

`cacheSubscribe.ts:17-18` unsubscribes with `listeners.splice(listeners.indexOf(listener), 1)`. When the listener is not in the list `indexOf` is -1 and `splice(-1, 1)` removes the **last** listener, which belongs to another hook. The cache plugin calls its stored `unSubscribeRef.current` again without knowing whether it already ran: `onMutate` and `onSuccess` call it first (`useCachePlugin.ts:109`, `:124`), and the unmount has already called it (`:61-63`).

Counterexample: hooks A and B on one `cacheKey`. A unmounts (listeners: B). A callback that kept A's `mutate` calls it: `onMutate` unsubscribes again, removes B, writes the cache, and subscribes the unmounted A. A third hook C mounts and calls `mutate('from C')`: B is not told.

Real React, test `mutate of an unmounted hook unsubscribes another hook from the cache`: C shows `from C`, B, mounted all along, shows `loaded`. Passes on React 18.3.1 and 19.3.1. Control without the late `mutate`: B shows `from C`.

Upstream: **not reported in this form** (searches for the unsubscribe and `splice` found nothing); the `cacheKey` subscription code was changed on `master`, where this no longer reproduces (the subscription is a layout effect that returns its own cleanup). Related closed items: pull request [#3000](https://github.com/alibaba/hooks/pull/3000) "follow cache key subscription changes", issue [#3064](https://github.com/alibaba/hooks/issues/3064) (subscriptions leak during SSR). Model fix: unsubscribing a hook that is not subscribed does nothing (`FixUnsub`).

### 5. In StrictMode, hooks on one `cacheKey` stop hearing each other

*Invariant `Subscribed`, StrictMode on. Severity: **low** (development only; under StrictMode's effect replay).*

`useCreation` subscribes during render, once. `useUnmount` unsubscribes in the cleanup that StrictMode runs right after the mount (`useCachePlugin.ts:56-63`), and nothing subscribes again: the hook is unsubscribed until its own first success, which calls the unsubscribe a second time (bug 4's cause) and so removes another hook's listener.

Real React, StrictMode, test `two hooks on one cacheKey stop sharing updates (StrictMode)`: A and B load. `A.mutate('from A')` leaves A on `from A` and B on `loaded`; then `B.mutate('from B')` leaves A on `from A`. Without StrictMode both show the last write (control). Passes on React 18.3.1 and 19.3.1. The model needs `FixUnsub` and `FixResub` to hold (`FixUnsub` alone is not enough).

Upstream: **not reported in this form.** Related: issue [#2526](https://github.com/alibaba/hooks/issues/2526) "useRequest在严格模式StrictMode下，缓存失效" (closed). No longer reproduces on `master` (same change as bug 4).

## Checked, no bug found

- Out-of-order answers: a superseded answer or failure is dropped by the `count` check, in every order the checker tried; the model has `loading` correct at rest once bug 1 is fixed.
- Calls after unmount: with all four plugins and two hooks, no poll, retry or loading-delay timer of an unmounted hook is live (`NoTimerAfterUnmount`), React 18 and 19.
- Polling with and without retry, without a cache: `PollingAlive` holds.
- Retry (`retryCount` 1, one back-off timer): with it on, `NoStuckLoading`, `PollingAlive` and `NoTimerAfterUnmount` hold. The retry count itself has no invariant.

## Not modelled

- Debounce and throttle (`useDebouncePlugin`, `useThrottlePlugin`): they rely on lodash timers; the model has no clock. Read, not checked.
- `refreshDeps` and `refreshDepsAction` as a separate path (it is the `[ready]` effect's neighbour and calls `refresh`; bug 1's trigger is the same `run`), `manual`, `defaultParams`, `refreshOnWindowFocus`, `pollingWhenHidden`, `pollingErrorRetryCount`, `onBefore`, `onSuccess`, `onError` and `onFinally` of the options, `runAsync` as a promise (the answer to its caller), `formatResult`, `useRequest` with a custom plugin, `customSetCache` and `customGetCache`, `cachePromise` (the shared promise of two hooks), and `useRequest`'s params (the model has none).
- A cache that exists when the hook mounts (a remount with data in the cache): the model mounts once. `cacheTime` is an event that drops the entry, not a timer started by the last write. `staleTime` is an event that makes the entry stale.
- The page is mounted once and `A` is closed once: no remount.
- Concurrent rendering. ahooks reads and writes in render (`useCreation` subscribes, `fetchInstance.pluginImpls` and `options` are assigned each render). The model does it in a layout effect, which differs for a render that React throws away (a transition, a Suspense mount, StrictMode's second render on React 18). See [#46](https://github.com/soasme/React.tla/issues/46).
- Time: a poll, retry or delay timer may fire at any point; their length is not compared. The order of two timers of one hook is free ([#75](https://github.com/soasme/React.tla/issues/75)).
- A server that answers with the value it held when the request was sent; the model never compares the answers.

Mistakes in the model found on the way, and fixed: an event could run before the mount effect (a click is not possible in that gap; events are now refused until the hook's mount effect ran, see the gap issue below); `NoTimerAfterUnmount` lacked the `Quiescent` guard; a check with two hooks, all plugins and StrictMode ran into the task bound and visited 2 states, so it is run with one hook.

## Gaps in React.tla met while modelling

- [#83](https://github.com/soasme/React.tla/issues/83) an event can be dispatched between a commit and the flush of its passive effects.
- [#84](https://github.com/soasme/React.tla/issues/84) a `Task` has no owner an invariant can see (the model copies the hook's name into every `arg`).
- Render-phase side effects (`useCreation` subscribing, plugin objects rebuilt in render): already [#46](https://github.com/soasme/React.tla/issues/46).
- Timers with an order, and a clock for `staleTime`, `cacheTime` and the polling interval: already [#75](https://github.com/soasme/React.tla/issues/75) and [#38](https://github.com/soasme/React.tla/issues/38).

## Rerun

```sh
# the model: finds the bugs (exit 12) and passes with the fixes (exit 0); about 25 minutes
cd examples/ahooks && ./run-all.sh
./check.sh NoStuckLoading ""                       # one check

# real React 18.3.1 and 19.3.1 with ahooks 3.11.0
cd repro && npm run install:all && npm test
```

See [`examples/ahooks/README.md`](../../examples/ahooks/README.md) for the constants and to run the tests on a build of `master`.

# TanStack Query 5.109.0

**Project:** [TanStack/query](https://github.com/TanStack/query), tag `@tanstack/react-query@5.109.0` (`@tanstack/query-core` 5.109.0), commit `9d9909666f9da3b25e944b85fac9c3d2d9255546` (the latest release tag of `@tanstack/react-query` when this was run). Read only; nothing was posted to the project.

**Result:** 3 bugs, all reproduced with the published `@tanstack/react-query@5.109.0` in real React 18.3.1 and 19.3.1, with and without `<StrictMode>` (16 tests per React version: 8 bug tests and 8 controls). Bug 1 is known upstream (closed without a fix). Bugs 2 and 3 are not reported in this form.

Model and tests: [`examples/tanstack-query/`](../../examples/tanstack-query/). Models by React.tla 0.2.0 with Manyan 0.38.1; the same models also pass under TLC 1.8.0.

## What was modelled

One `useQuery({ queryKey, queryFn })` for one key, from `packages/query-core/src/{query,queryObserver,retryer,queryClient}.ts` and `packages/react-query/src/useBaseQuery.ts`. This slice because it is where the timing is: a `Query` outlives the component, its fetch can be cancelled, restarted, retried and invalidated while observers come and go, and `useBaseQuery` hands the observer to React through effects.

- **`Query`**: `state` (`data`, `status`, `fetchStatus`, `isInvalidated`), `fetch(options, { cancelRefetch })` (join the fetch in flight, or cancel it silently and restart when there is data), the revert state, `removeObserver` (cancel and revert if the `queryFn` read `signal`, otherwise `cancelRetry()`), `invalidate()`, `onFocus`.
- **`Retryer`**: the `queryFn` call that answers with the server's version at the time of the call, success or failure, `retry` with one retry, `isRetryCancelled`, `continueRetry()`, the retry delay as a step.
- **`QueryObserver`**: `onSubscribe` (`addObserver`, `shouldFetchOnMount`, `updateResult`), unsubscribe (`destroy`), `createResult` including the optimistic fetching state of an observer without listeners, `setOptions` as a call of `updateResult`, `#currentResult` as the store's snapshot.
- **`useBaseQuery`**: the `setOptions` effect on every render, then the subscribe effect of `useSyncExternalStore`, in that order, StrictMode replay, unmount and mount again.
- **`queryClient.invalidateQueries({ queryKey })`** as a mutation's `onSuccess` would call it (the server changes, then the query is invalidated, with `refetchType: 'active'`), `refetch()` (cancelRefetch true), and window focus (`refetchOnWindowFocus`, cancelRefetch false).

Each case of `Act` and each helper in `TanstackQuery.tla` names the source lines it stands for. Everything asynchronous (the `queryFn` answering or failing, the retry delay) is a step of `Env`, because the promise outlives the component.

## Invariants

Checked when React and the network are idle (`Quiescent` and no retryer running):

| invariant | in words |
|---|---|
| `InvalidationKept` | when the query holds data older than the server's version at the last invalidation, `isInvalidated` is still true (so the next mount, focus or refetch reloads it) |
| `NoLostRetry` | a mounted observer is never left with an error that exists only because an unmount cancelled the retry |
| `NoStuckFetching` | `fetchStatus` is `fetching` only while a retryer runs |
| `ScreenIsQuery` | the `Screen` that `Q` renders shows the query's `data` and `fetchStatus` |
| `DataNeverGoesBack` | the query never holds an older version than it held before |

Non-vacuity: each invariant was made to fail on a deliberately broken copy of the model (the observer never updating its result: `ScreenIsQuery`; a fetch that never leaves `fetching`: `NoStuckFetching`; a revert that drops the data: `DataNeverGoesBack`), and `InvalidationKept` and `NoLostRetry` fail on the model of the real code.

## Runs

Bounds: up to 5 events (mount or unmount, mutation, focus, refetch), 3 mounts of `Q`, one retry. `./run.sh` runs each invariant alone on React 18 and 19, StrictMode off and on (4 runs each). Exit 12 means violated.

| invariant | default (`staleTime` Infinity, `retry` 1) | `staleTime` 0 | `UsesSignal` | `retry` 0 |
|---|---|---|---|---|
| `InvalidationKept` | violated, 248 states | violated | violated | violated |
| `NoLostRetry` | violated, 7,722 states | holds | holds | holds |
| `NoStuckFetching`, `ScreenIsQuery`, `DataNeverGoesBack` | hold, 14,805 states | hold | hold | hold |

With the fixes switched on (`TanstackQueryFixed.tla`: `FixInvalidate = 2`, `FixRetry`), all five hold: exit 0, 15,183 states, no state left. `FixInvalidate = 1` (a trailing fetch for the observer only) still violates `InvalidationKept`, and its counterexample is bug 2. React 18 and 19 and StrictMode on and off give the same state counts for this model: React's replay of effects is an atomic step and ends in the same world; the tests on real React are what covers the two versions.

## Bugs

### 1. `invalidateQueries()` during the first fetch of a query is forgotten

*Invariant `InvalidationKept`. Severity: **medium** (wrong data shown after a mutation: the list does not show the change until the next focus, mount or refetch; with `staleTime: 0` the next window focus heals it, with a longer `staleTime` it lasts that long).*

Counterexample, in React terms:

1. `Q` mounts; `useQuery`'s subscribe starts the first fetch of the key (request 1, made when the server held version 1).
2. A mutation succeeds: the server now holds version 2, and its `onSuccess` calls `invalidateQueries({ queryKey })`. `invalidate()` sets `isInvalidated`; `refetchQueries` calls `query.fetch(undefined, { cancelRefetch: true })`.
3. `Query.fetch` can only cancel and restart when `state.data !== undefined` (`query.ts:725`). There is no data yet, so it joins the fetch in flight (`query.ts:728-732`) and starts no request.
4. Request 1 answers with version 1. The `success` reducer sets `isInvalidated: false` (`successState`, `query.ts:1094-1100`). Nothing fetches again.

The page shows version 1 with `isInvalidated: false`, and the server holds 2.

Real React, test `invalidateQueries during the first fetch is forgotten: the page keeps data from before it`: after the call there is still 1 request, the old request answers `1`, and the screen is `data=1 error=none fetching=false` with `isInvalidated === false` and no new request. Control: during a refetch (the query has data) `invalidateQueries` cancels the request and starts a new one, and the screen shows `data=2`.

```sh
cd examples/tanstack-query/repro && npm run install:all && npm test
```

Upstream: **known, closed without a fix.** Issue [TanStack/query#8530](https://github.com/TanStack/query/issues/8530) "invalidateQueries not invalidating outgoing first request" (closed as not planned, 2025-10-15); issue [#11526](https://github.com/TanStack/query/issues/11526) "invalidateQueries should preserve refetch intent during initial fetch" (closed as a duplicate, 2026-11-02); the fix pull requests [#11529](https://github.com/TanStack/query/pull/11529) and [#12496](https://github.com/TanStack/query/pull/12496) were closed without merging. Model fix (`FixInvalidate = 1`): a fetch that was invalidated while it ran keeps `isInvalidated` and an attached observer fetches again when it ends. Not applied to TanStack Query's code.

### 2. `invalidateQueries()` while nothing observes the query and a fetch runs is forgotten too

*Invariant `InvalidationKept`, with the fix of bug 1 switched on. Severity: **medium** (wrong data shown on the next mount; with `staleTime` above 0 it is served from the cache without a request for that long).*

1. `Q` mounts and its fetch is in flight (the `queryFn` does not read `signal`, so the unmount below does not cancel it).
2. The user leaves the page. The last observer is removed (`removeObserver`, `query.ts:641-657`: only `cancelRetry()`); the fetch continues so that its result is cached.
3. A mutation elsewhere calls `invalidateQueries`. `invalidate()` sets `isInvalidated`, but `refetchType: 'active'` finds no active query, so nothing is refetched.
4. The fetch, which began before the invalidation, ends: `isInvalidated: false`.
5. The user returns. With `staleTime: Infinity` (any `staleTime` that has not run out) the data is fresh, `shouldFetchOnMount` is false, and the old data is shown.

Real React, test `invalidateQueries while the page is unmounted and a fetch runs is forgotten: a later mount shows old data`: `isInvalidated` is `true` after the invalidate and `false` after the fetch ends; on the new mount there is still 1 request and the screen shows `data=1`. Control: invalidating after the fetch ended makes the new mount fetch and show `data=2`.

Upstream: **not reported in this form.** The issues above concern an initial fetch under a mounted observer, and the descriptions of the pull requests (a refresh by the observer after the fetch) do not mention a query without observers, where `refetchType: 'active'` finds nothing to refresh. What this needs is that the invalidation survives the fetch's `success` (`isInvalidated` stays true). Model fix (`FixInvalidate = 2`).

### 3. An unmount during a fetch cancels its retries for good, when the page mounts again without fetching

*Invariant `NoLostRetry`, with `staleTime` above 0. Severity: **low** (an error is shown for a failure that would have been retried; it heals at the next focus, because an error sets `isInvalidated`, or at the next refetch).*

1. The page has data (`staleTime: Infinity`) and refetches (the `refetch()` button, `retry: 1`).
2. The user leaves the page and comes back. The unmount removes the last observer: the `queryFn` did not read `signal`, so `removeObserver` calls `retryer.cancelRetry()` (`query.ts:657`), which only sets `isRetryCancelled`.
3. The mount calls `shouldFetchOnMount`: the data is fresh, so no fetch starts and `continueRetry()` (called only from `Query.fetch`, `query.ts:730`) never runs.
4. The `queryFn` fails (or, in the second test, it had failed and was waiting out `retryDelay`). `retryer.ts:262` and `:282` see `isRetryCancelled` and reject instead of retrying.

The page shows its data and `error=boom`, although the retry would have succeeded.

Real React, tests `a refetch that fails after an unmount and a mount without fetch is not retried` and `an unmount in the retry delay of a refetch cancels the retry for a page that mounts again`: 2 calls, no third, screen `data=1 error=boom fetching=false`. Control tests: the same failure without the unmount calls the `queryFn` a third time and shows the data without error.

Upstream: **not reported in this form.** Issue [#3031](https://github.com/TanStack/query/issues/3031) "failed queries won't continue retries when unmounting and remounting while waiting for the retry" (closed 2021-11-28) is the same mechanism for a mount that does fetch; its fix, `continueRetry()` in `Query.fetch`, does not cover a mount that does not fetch. Model fix (`FixRetry`): `onSubscribe` continues the retry when it does not fetch.

## Not modelled

- A changing key: `placeholderData` and `keepPreviousData`, `select`, `initialData`, `enabled` toggled. The model has one key, so `shouldFetchOptionally` is never true.
- Suspense mode (`useSuspenseQuery`, `fetchOptimistic`, `ensureSuspenseTimers`), error boundaries (`throwOnError`, `QueryErrorResetBoundary`), `isRestoring`, `subscribed: false`, `notifyOnChangeProps` and tracked properties (every change of the result renders).
- `useMutation`, `MutationObserver` and optimistic updates with rollback (`onMutate`, `cancelQueries`, `setQueryData`); `cancelQueries` and `setQueryData` calls on a query in flight.
- Timers and the clock: `staleTime` is either 0 or infinite (the `staleTimeout` that makes data stale later is not a step), `gcTime` (a query is never removed from the cache), `refetchInterval`, `retryDelay` as a length. The retry delay is one step.
- `networkMode` and the paused state (`onlineManager`, `fetchStatus: 'paused'`), `refetchOnReconnect` (same path as focus), `refetchIntervalInBackground`.
- `notifyManager`'s scheduling: a notification reaches the component at once, not in a later task; and `observer.getOptimisticResult` assigning `#currentResult` during render (a render React may drop writes to the observer).
- More than one observer or one key; `structuralSharing`; `InfiniteQueryObserver`; hydration and the persisters.
- The model treats `queryFn` as returning the server's version at the call; `refetchOnMount` and `retryOnMount` are at their defaults.

## Gaps in React.tla met while modelling

- [#107](https://github.com/soasme/React.tla/issues/107) `Do` for the subscribe and unsubscribe of `useSyncExternalStore`, in hook order (`QueryObserver.subscribe` attaches to a query and may fetch).
- [#108](https://github.com/soasme/React.tla/issues/108) a `getSnapshot` that reads a per-instance store (the observer made by `useState`).
- Already filed: [#96](https://github.com/soasme/React.tla/issues/96) (`Render` writes the world: `getOptimisticResult` assigns `#currentResult`), [#97](https://github.com/soasme/React.tla/issues/97) (subscribers told only when the store emits), [#38](https://github.com/soasme/React.tla/issues/38) (timers and a clock for `staleTime` and `gcTime`).

## Rerun

```sh
# model: finds the bugs (exit 12), and passes with the fixes (exit 0)
cd examples/tanstack-query
manyan -DTLA-Library=../../modules -noGenerateSpecTE TanstackQuery.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE TanstackQueryFixed.tla
./run.sh            # one invariant at a time, React 18 and 19, StrictMode off and on

# real React 18.3.1 and 19.3.1 with @tanstack/react-query 5.109.0
cd repro && npm run install:all && npm test
```

See [`examples/tanstack-query/README.md`](../../examples/tanstack-query/README.md) for the constants.

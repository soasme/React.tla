# SWR 2.5.1

**Project:** [vercel/swr](https://github.com/vercel/swr), tag `v2.5.1`, commit `7173e55b2a175dee455612c5fa067383345c392f` (the latest stable tag; `v2.6.0-beta.0` is newer). Read only; nothing was posted to the project.

**Result:** 3 bugs, all reproduced with the published `swr@2.5.1` in real React 18.3.1 and 19.3.1, with and without `<StrictMode>`. One is an open issue upstream, one has an open fix pull request, and one is not reported in this form.

Model and tests: [`examples/swr/`](../../examples/swr/). Models by React.tla 0.2.0 with Manyan 0.38.0.

## What was modelled

The request bookkeeping of `useSWR` for **one key**, from `src/index/use-swr.ts` and `src/_internal/utils/mutate.ts`:

- the module-level tables the hooks share: the cache entry (`data`, `error`, `isValidating`, `_c`), `FETCH[key]` (the request in flight, kept for `dedupingInterval` after it finishes), `MUTATION[key]` (start and end timestamps of the latest mutation) and the timestamp counter;
- `revalidate()` from the request to its answer, success and failure: deduplication, the `FETCH` ownership check, the `MUTATION` check, `cleanupState`;
- revalidation on mount (immediate, or after `requestAnimationFrame` when data exists) and on focus, `unmountedRef`, the subscription list `EVENT_REVALIDATORS[key]`;
- `mutate(key)` (revalidate only), `mutate(key, asyncWrite, { optimisticData })` with success, failure and rollback, overlapping mutations, and `mutate(() => true, undefined, { revalidate: false })` (the documented cache clear), with the page unmounted and mounted again;
- two hooks on the key: `Todo` (`useSWR(key, fetcher)`) and, with `HasReader`, a `Reader` (`useSWR(key)`, no fetcher) rendered first. Both read the cache through `useSyncExternalStore`.

Each case of `Do` in `Swr.tla` names the source line it stands for (lines are those of the tag). A request is two tasks, a success and a failure, that cancel each other. Responses finish in any order. The fetcher answers with what the server held when the request was made.

## Invariants

Checked when React and the network are idle (`Quiescent /\ tasks = <<>>`), for the mounted `Todo`:

| invariant | in words |
|---|---|
| `NoStuckSpinner` | `isValidating` is false when no request is in flight |
| `ErrorIsCurrent` | an error is on screen only if the latest request to fail started after the latest one to succeed |
| `ShowsServerData` | with no error and data present, the data is what the server holds |
| `NotEmpty` | with no error, a mounted hook that has a fetcher does not sit on an empty cache |

Each one is violated by a model of the unfixed code (below), so none can pass for being vacuous.

## Runs

Bounds: up to 3 events (clicks, focus, mutate, clear), 3 mounts of each component, 6 tasks in flight (`Bounded(3, 6)`); one key; one `Todo`. Without fixes, one invariant at a time, exit 12 means violated:

| invariant | React 18 and 19, StrictMode on and off, no `Reader` | with `Reader` |
|---|---|---|
| `ErrorIsCurrent` | violated | violated |
| `NotEmpty` | violated | violated |
| `NoStuckSpinner` | holds (196,207 to 200,047 states) | violated |
| `ShowsServerData` | holds (196,207 to 200,047 states) | violated |

With the three fixes switched on (`SwrFixed.cfg`), all four invariants hold in all 8 combinations of React 18/19, StrictMode on/off and with/without `Reader`: exit 0, 144,080 states (StrictMode off) or 147,312 (on), no state left. The model does not use anything that differs between React 18 and 19, and the counts are the same for both; the tests on real React are what covers the two versions.

## Bugs

### 1. A request that was replaced writes its error next to the newer data

*Invariant `ErrorIsCurrent`. Severity: **medium** (wrong error state shown, `onError` and retry for a request that no longer counts; heals at the next successful revalidation).*

Counterexample, in React terms:

1. `Todo` mounts and asks for the list (request 1; under StrictMode the second effect run sees `FETCH[key]` and starts no other).
2. The app calls `mutate()` (a revalidation, here a refresh button). `FETCH[key]` is deleted and request 2 starts without deduplication.
3. Request 2 answers: `data` is shown, no error.
4. Request 1 now fails (a timeout, a 401 from an expired session). The success path checks that it still owns `FETCH[key]` (`use-swr.ts:594`) and drops its answer. The `catch` block (`use-swr.ts:650-706`) has no such check: it writes `error` into the cache, calls `onError`, and schedules `onErrorRetry`. If request 2 were still in flight, it would also clear `isValidating` early.

The screen shows the new data and `error: timeout`.

Real React, test `a failure of a replaced request shows as the error of newer data`: the asserted screen is `data=fresh error=timeout`, and `onError` ran once. Passes on React 18.3.1 and 19.3.1, StrictMode on and off. (The tests turn `shouldRetryOnError` off because the model has no retry.)

```sh
cd examples/swr/repro && npm run install:all && npm test
```

Upstream: **open issue [vercel/swr#4354](https://github.com/vercel/swr/issues/4354)** "A rejection from a superseded request overwrites the newer result (error path lacks the FETCH ownership check)", opened 2026-10-13, describes exactly this. Model fix: in the model, a failure only writes the error while `FETCH[key]` is its request (`FixStaleError`). Not applied to swr's code.

### 2. `mutate()` hands the revalidation to the first subscribed hook, even if it has no fetcher

*Invariants `NoStuckSpinner`, `NotEmpty`, `ShowsServerData`, with a `Reader`. Severity: **medium** (a stuck loading state or an empty cache that nothing reloads; in one variant a value the server never had stays on screen).*

The page has `useSWR(key)` (no fetcher, a pattern for reading shared data) rendered before `useSWR(key, fetcher)`. `mutate` deletes `FETCH[key]` and then calls only `EVENT_REVALIDATORS[key][0]` (`mutate.ts:107-110`). That is the first hook, which has no fetcher, so its `revalidate()` returns false (`use-swr.ts:479-486`) and no request starts. Whatever was in flight lost its entry in `FETCH`.

Counterexamples from the model, each reproduced:

- **Stuck loading.** `Todo` mounts, request 1 is in flight. The app calls `mutate()`. Request 1 answers: `FETCH[key]` is gone, so the answer is dropped (`use-swr.ts:594`) without clearing `isValidating`. The screen stays at `data=undefined loading=true validating=true`, and no request is ever made. Test: `mutate() with a fetcherless hook mounted first drops the request in flight`.
- **Empty after rollback.** The load is in flight when an optimistic `mutate(key, write, { optimisticData, rollbackOnError })` starts. The load answers and is discarded (a mutation is running). The write fails and the cache rolls back to `undefined`. The revalidation after the mutation goes to the `Reader` and nothing loads. The screen is `data=undefined loading=false validating=false`. Test: `a rolled back optimistic update leaves the cache empty when a fetcherless hook is first`.
- **A value the server never had.** Two overlapping optimistic mutations on an empty cache. The first is confirmed by the server and, because the second began, its answer is not written (`mutate.ts:175`). The second fails and rolls back to what it took as committed, the first one's optimistic value (`mutate.ts:140`). Nothing reloads, so the screen keeps `optimistic 1` while the server has the confirmed value. Test: `after a failed second optimistic update the hook keeps a value the server never had`.

Controls: without the `Reader`, `mutate()` starts a request and the hook shows the server data.

Upstream: **not reported in this form.** The same root cause, only `revalidators[0]` being asked, is open issue [vercel/swr#2333](https://github.com/vercel/swr/issues/2333) (the first hook's `isPaused()` blocks the others). A pull request that calls all revalidators, [#4121](https://github.com/vercel/swr/pull/4121), was closed without merging. The effects found here (the dropped in-flight request, stuck loading, the rollback to empty, and a fetcherless first hook as the trigger) are not in either. Model fix: ask the first hook that has a fetcher (`FixOrphan`).

### 3. A hook that mounts within `dedupingInterval` of a cache clear never fetches

*Invariant `NotEmpty`. Severity: **low** (needs a remount inside the 2 s default window; the hook stays empty with `isLoading: false` until the next focus, reconnect or poll).*

The documented clear, `mutate(() => true, undefined, { revalidate: false })`, does not delete `FETCH[key]`, which stays for `dedupingInterval` after the last request. A `Todo` that mounts in that window skips its mount request because `FETCH[key]` exists (`use-swr.ts:850`). Later revalidations wait on the old promise and its answer is discarded by the `MUTATION` check (`use-swr.ts:620-629`).

Counterexample: `Todo` mounts, request 1 is in flight, the page is closed and the cache cleared (`mstart`, `mend` set, `FETCH` kept), request 1 answers (discarded), the page opens again: no request, no data. The test follows the usual order instead, which is the same bug: load, answer, close, clear, open again inside the window gives `requests.length` unchanged and `data=undefined loading=false`. Control: with `dedupingInterval: 20` and a wait of 60 ms the remount fetches.

Upstream: **open pull request [vercel/swr#4382](https://github.com/vercel/swr/pull/4382)** "fix: refetch when a mutation emptied the cache inside the deduping interval" (opened 2026-11-05, says it fixes #2877). Model fix: the clear also drops `FETCH[key]` (`FixClear`).

## Not modelled

- Pagination and infinite loading (`useSWRInfinite`), `useSWRMutation`, `useSWRSubscription`, Suspense mode, `fallback` and preload/server data, `keepPreviousData`, `refreshInterval` polling, `isPaused`, `loadingTimeout`, `onDiscarded`/`onSuccess` callbacks, `revalidateOnReconnect` (same code path as focus), `focusThrottleInterval` (a focus the model allows may be throttled), `revalidateIfStale: false`, `revalidateOnMount`.
- Error retry (`onErrorRetry`, `shouldRetryOnError`): the model has none, and the tests turn it off. With the default it would reload after a few seconds, so bug 1's error then lasts until that retry.
- More than one key, and a key that changes.
- The `_c` reset after the revalidation of a mutation (`mutate.ts:206`); `_c` is reset when the mutation settles.
- `hasRevalidator && error` in the mount condition (`use-swr.ts`, `shouldDoInitialRevalidation`), and the render-time `isValidating` default before the first effect.
- The server answers with the value it held when the request was made; a request processed later is not a case.
- Time: `dedupingInterval` is a timer that may fire at any point after the answer.
- `mutate` with a cleared cache while a hook is mounted and `revalidate: false`: it leaves the hook empty by request, so the model offers a clear only while the page is closed.

Observed while building the tests, not part of the model: with a custom `provider` and `<StrictMode>`, two of the first test versions behaved differently on React 19.3.1 than on 18.3.1. In an instrumented run, the `FETCH` table `mutate` used was another object than the hook's. The tests therefore use swr's default cache. This looks like open pull request [vercel/swr#4381](https://github.com/vercel/swr/pull/4381) "preserve provider request state across StrictMode effect replay". It was not analysed further.

## Gaps in React.tla met while modelling

- [#49](https://github.com/soasme/React.tla/issues/49) a `Task` that can finish with a result or an error (the model uses two tasks that cancel each other).
- [#50](https://github.com/soasme/React.tla/issues/50) a settled `Task` that a later caller awaits again (a promise in a table, as `FETCH[key]`).
- Timers and a clock for `dedupingInterval`: already [#38](https://github.com/soasme/React.tla/issues/38).

## Rerun

```sh
# model: finds the bugs (exit 12), and passes with the fixes (exit 0)
cd examples/swr
manyan -DTLA-Library=../../modules -noGenerateSpecTE Swr.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE -config SwrFixed.cfg Swr.tla

# real React 18.3.1 and 19.3.1 with swr 2.5.1
cd repro && npm run install:all && npm test
```

See [`examples/swr/README.md`](../../examples/swr/README.md) for the constants and to check one invariant at a time.

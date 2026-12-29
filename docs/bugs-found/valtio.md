# valtio 2.3.2

**Project:** [pmndrs/valtio](https://github.com/pmndrs/valtio), tag `v2.3.2` (the latest
stable release; `v3.0.0-alpha.0` is newer and a rewrite, see below), commit
`15c64d4d7a7a9bd55d750fa6a317b440978a2b25`. The repros use `valtio@2.3.2` from npm. Read-only
clone; the models quote no project code beyond one-line comments. Nothing was posted upstream.
**Checked with:** Manyan 0.38.0, React.tla 0.2.0, real React 18.3.1 and 19.3.1 on jsdom 26.1.0
with `act`, StrictMode on and off.
**Result:** 3 bugs, all reproduced in real React 18 and 19. Two were found by the models, one
by reading `react.ts` (React.tla cannot express it). The model of `useSnapshot` itself holds.

Everything is in [`examples/valtio/`](../../examples/valtio).

## What was modelled

| model | what it holds |
|---|---|
| `ValtioSnapshot.tla` | `src/react.ts` (`useSnapshot`, 174 lines) over `subscribe` in `src/vanilla.ts`: a component that reads property `a` and never `b`. `useSyncExternalStore`'s subscribe is `subscribe(proxy, cb, sync); cb()`, and `getSnapshot` returns `lastSnapshot.current` when `isChanged` finds no read property changed. `lastSnapshot` is written in a layout effect. Vanilla `subscribe` batches with one microtask per listener, skipped if the unsubscribe ran first, or calls the callback inside the write (`sync`). The proxy is written from outside React, at any step. A parent can unmount the component and mount it again. |
| `ValtioSnapCache.tla` | `snapshot()` and `createSnapshotDefault` in `src/vanilla.ts` (459 lines): the per-version `snapCache`, filled in key order, with a getter that throws once a nested object is `null`. A click handler calls `snapshot()`. |

Bounds: `ValtioSnapshot` at most 3 writes (`a` flips 0/1, `b` counts), 2 toggles of the
mount, one listener at a time, 2 mounts. `ValtioSnapCache`: 2 writes, 3 clicks.
No `CONSTRAINT` beyond `Bounded` cuts anything else.

**Not modelled:** nested proxies and the version propagation of `ensureVersion` (read, no
failure seen), `proxy-compare`'s `isChanged` itself (reduced to "did
`a` change"), `ref`, `proxyMap`, the `utils` (`subscribeKey`, `watch`, `devtools`, ...),
`use(promise)` in snapshots, the debug-value effect, and the server snapshot. A store write
between a render and its commit is not modelled: `lastSnapshot` is the store at the commit.
React's own `useSyncExternalStore` checks (after subscribing, and before a transition commits)
are not modelled, because `getSnapshot` reads a ref ([#70](https://github.com/soasme/React.tla/issues/70)).
`Render` cannot write the snapshot cache, so the read in `ValtioSnapCache` is a handler
([#46](https://github.com/soasme/React.tla/issues/46)). Errors are a flag, not an exception
([#71](https://github.com/soasme/React.tla/issues/71)). Notifications that are batched are an
`Env` step that picks a pending listener ([#47](https://github.com/soasme/React.tla/issues/47),
[#40](https://github.com/soasme/React.tla/issues/40) describe what would make it direct).

## Invariants

* `ShowsA`: when React is quiescent and no batched notification is pending, the screen shows
  the store's `a`. Holds for batched and sync notification, StrictMode on and off, React 18 and
  19. It fails when the `cb()` after subscribing is dropped (`Broken=TRUE`), so it can fail. (In
  real React `useSyncExternalStore` makes the same check by itself, so that run is a sanity
  check of the invariant, not a finding.) It fails with a throwing sync listener: bug 2.
* `NoLeak`: when quiescent, one vanilla listener for each mounted component, none for an
  unmounted one. Holds. It fails when the cleanup does not unsubscribe (checked by editing the
  model).
* `Complete` (`ValtioSnapCache`): a `snapshot()` that returns has every key of the state.
  Violated: bug 1.

## Bug 1: after a getter throws, `snapshot()` returns half a snapshot at the same version (high)

Severity: high. The screen shows wrong data and no error, and the trigger is narrow (a getter
on a proxied object that throws, such as `get title() { return this.user.name }` once `user` is
`null`).

`createSnapshotDefault` puts the new snapshot in `snapCache` for the current version
(`snapCache.set(target, [version, snap])`, `src/vanilla.ts`) before it copies the properties.
If a getter throws while it copies, the throw leaves the half-filled snapshot in the cache. The
next `snapshot()` of the same version returns it without an error.

Counterexample (`manyan ValtioSnapCache.tla`, exit 12), in React terms:

1. `state.user = null` makes the getter throw; the version is 2.
2. First click, `snapshot(state)`: key `x` is copied, the getter of `y` throws. The call
   throws, and `{x}` stays in the cache for version 2.
3. Second click, same version: the cache hits and `snapshot(state)` returns `{x}`, with no
   `y` and no `z`.

With `useSnapshot` it is worse. The write calls `handleStoreChange`, whose `getSnapshot()`
throws; `useSyncExternalStore` swallows that and re-renders. The render's `getSnapshot()` then
gets the cached half snapshot and does not throw, so the error boundary never shows.

Real React (`repro.test.mjs`; `npm run react:18 && npm test`, and `react:19`), both fail on
18.3.1 and 19.3.1, StrictMode on and off, with the control (a getter that does not throw)
passing:

```
not ok 1 - strict=false: snapshot() throws every time the getter throws
  expected: 'threw'                      (got the keys of the half snapshot)
not ok 2 - strict=false: a component whose getter throws keeps showing the error, not half a snapshot
  error: 'the screen shows: title=undefined label=L after=undefined'
ok 3 - strict=false: control, a getter that does not throw
```

Fix, in the model (`Fixed = TRUE` passes on all four configurations) and in a patched copy of
`valtio@2.3.2` (all four tests of bug 1 pass): call `snapCache.set` after the loop.

Upstream status: not reported upstream. Searched `pmndrs/valtio` issues and PRs for getter,
throw, snapshot cache and partial snapshot. `v3.0.0-alpha.0` does not show it (getters are not
run when a snapshot is copied).

## Bug 2: a listener that throws hides a write from every listener after it (medium)

Severity: medium. A component stays on the old value while the store holds the new one (a
lost update). The trigger is narrow: a `subscribe(state, fn, true)` callback that throws.

`notifyUpdate` calls the listeners with `listeners.forEach(...)`, and a sync listener runs
inside the write. If one throws, the `forEach` stops, so the listeners after it, those of
`useSnapshot` components that mounted later, whether they are sync or batched, do not run
and do not schedule their microtask. The write throws into its caller after the value changed.
Nothing tells the component. The next write, if the throwing listener throws again, also does
not reach it.

Counterexample (`manyan ValtioSnapshot.tla` with `Thrower=TRUE`, exit 12): the component
mounts and subscribes after the sync logger; a write sets `a` to 1; the logger throws; at rest
the screen shows 0 and the store holds 1. Both `Sync=TRUE` and `Sync=FALSE` fail.

Real React: tests 4 and 6 of each StrictMode block fail on 18.3.1 and 19.3.1; the controls
(no throwing listener, sync and batched) pass:

```
not ok 4 - strict=false: a throwing sync listener added first does not hide a write from a sync useSnapshot
  expected: 'n=1'   actual: 'n=0'
not ok 6 - strict=false: the same for a batched useSnapshot, which comes after the throwing listener
ok 7 - strict=false: control, batched useSnapshot without the throwing listener
```

Fix, in the model (`Isolate=TRUE` passes) and in a patched copy (try/catch around each
listener, rethrow the first error after the loop; tests 4 and 6 pass): isolate each listener.

Upstream status: not reported upstream. `v3.0.0-alpha.0` isolates listener errors (rethrown
in a microtask), so it is not affected.

## Bug 3: a transition render of a `useSnapshot` component is thrown away and run again (low)

Severity: low (a second render, and the transition is rendered without time slicing; no wrong
data).

Found by reading `react.ts`; the checker did not find it and React.tla cannot express it
([#70](https://github.com/soasme/React.tla/issues/70)). After a commit, `getSnapshot` returns
`lastSnapshot.current` when no property that the component read changed. If a property it
does not read changed since the last commit, `lastSnapshot.current` is older than the
snapshot the render took, and the two differ in identity. React calls the render's own
`getSnapshot` once more before it commits a transition render
(`isRenderConsistentWithExternalStores`). That closure is past its render, so it returns the
old snapshot, React sees a different value, takes it for tearing and renders the tree again
synchronously.

Steps: mount a component that reads `a`; `state.b++` (it does not read `b`);
`startTransition(() => setN(1))` in its parent. The component renders twice for the one
transition. The control, a plain `useSyncExternalStore(subscribe, () => snapshot(state).a)`,
renders once, and so does the same `useSnapshot` component when `b` did not change.

```
not ok 8 - strict=false: a transition renders a useSnapshot component once after an unread property changed
  error: expected: 1, actual: 2           (StrictMode: 2 and 4)
ok 9 - strict=false: control, no change before the transition
```

Fails on React 18.3.1 and 19.3.1. Upstream status: not reported upstream (searched
transitions, concurrent rendering, `isChanged`, `lastSnapshot`). `v3.0.0-alpha.0` renders once
(its `useSnapshot` was rewritten, and PR [#1310](https://github.com/pmndrs/valtio/pull/1310)
tests that a transition commits the current state).

## Checked, no bug found

* `useSnapshot` subscribe/unsubscribe in effects, `cb()` after subscribing, StrictMode's
  setup, cleanup, setup, unmount and remount, batched and sync notification, the `isChanged`
  shortcut for an untracked property (`ValtioSnapshot.tla`, the 16 runs without the throwing listener or `Broken`; the invariants hold).
* A batched notification is skipped after the unsubscribe ran (`isListenerActive`): no leak
  and no late update of an unmounted component.

## Rerun

```sh
pip install manyan                                  # 0.38.0
cd examples/valtio
manyan -add https://github.com/soasme/React.tla && ./run.sh
npm install && for v in 18 19; do npm run react:$v && npm test; done
```

Gaps in React.tla found here: [#70](https://github.com/soasme/React.tla/issues/70) (`getSnapshot`
that reads refs), [#71](https://github.com/soasme/React.tla/issues/71) (errors thrown by
handlers and writes). Also needed: [#46](https://github.com/soasme/React.tla/issues/46),
[#47](https://github.com/soasme/React.tla/issues/47), [#40](https://github.com/soasme/React.tla/issues/40).

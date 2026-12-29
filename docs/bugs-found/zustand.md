# zustand 5.1.1

Project: [pmndrs/zustand](https://github.com/pmndrs/zustand), release `v5.1.1`, commit `599b8d288c51ce2b395bbeb27f2f6f53bef2fbc9`. Checked with React.tla 0.2.0 and Manyan 0.38.0, under React 18 and 19, StrictMode on and off.

Files: [examples/zustand](../../examples/zustand).

## What was modelled

* `src/vanilla.ts` and `src/react.ts`: `createStore`, `setState`, `subscribe`, and `useStore` as `useSyncExternalStore`, with the store changing from a click and from outside React (`ZustandStore.tla`).
* `src/middleware/persist.ts`: hydration with an asynchronous storage (AsyncStorage, localForage, IndexedDB), the page pattern `skipHydration: true` plus `rehydrate()` in an effect, `onFinishHydration`, `hasHydrated`, `hydrationVersion`, the write of `setState`, the default `merge`, and `clearStorage()` (`ZustandPersist.tla`).

## Invariants

* `ShowsStore`: at rest, the counter on screen is the store's count.
* `ScreenIsSaved`: at rest, with no hydration in flight, the store's state is what the storage holds, so a reload shows what the user saw.
* `UntouchedFieldSurvives`: a field the user never edited is not erased from the storage.
* `NotStuckLoading`: a page that waits for `onFinishHydration` leaves its loading state once no hydration is in flight.

Bounds: one component, two clicks, one `clearStorage()`, at most two mounts and four tasks (`Bounded(2, 4)`). The `ZustandStore` check fails when `getSnapshot` is broken, so it can fail. `ZustandPersistFixed` passes all three persist invariants with those bounds.

## Results

| React | StrictMode | ZustandStore | ZustandPersist | ZustandPersistClear | ZustandPersistFixed |
|---|---|---|---|---|---|
| 18 | on, off | no error | `UntouchedFieldSurvives` violated | `NotStuckLoading` violated | no error |
| 19 | on, off | no error | `ScreenIsSaved` violated | `NotStuckLoading` violated | no error |

The first persist invariant to fail differs only because the checker stops at the first one; both are violated by the same trace.

## Bugs

### 1. A `setState` before an async hydration finishes erases the saved state and loses the click on screen

Severity: **high** (data loss: fields the user never touched are erased from storage; wrong data shown).
Upstream: not reported as such. Related, closed: [#562](https://github.com/pmndrs/zustand/issues/562) (persisted state overridden by a `setState` in `useEffect`, async localForage). The storage overwrite was not found in the issue and PR search.

Counterexample (`ZustandPersist`):

1. The page mounts. Its effect calls `rehydrate()`. `getItem` is called and reads `{a: 5, b: 7}`; it has not answered.
2. The user clicks: `setState({a: 1})`. `api.setState` calls `setItem()` at once, which writes the whole current state, `{a: 1, b: 0}` (the defaults plus the click), over the saved `{a: 5, b: 7}`.
3. `getItem` answers with the `{a: 5, b: 7}` it read in step 1. The default `merge` puts the persisted values over the current ones, and hydration calls `set(..., true)`.

The screen shows `a=5 b=7`, so the click is gone. The storage holds `a=1 b=0`: `b` is lost for good, and a reload shows `a=1 b=0`, unlike what the screen showed. Source: `setItem` in `api.setState`, and `hydrate()`, `src/middleware/persist.ts`.

Real React (`persist.test.mjs`, test 2), React 18.3.1 and 19.3.1, both fail the same way:

```
$ cd examples/zustand/repro/react-19.3.1 && node --test --test-force-exit ../persist.test.mjs
#   screen: ready a=5 b=7 | storage: {"a":1,"b":0}
not ok 2 - a click before the storage answers does not erase what was saved
  AssertionError: storage lost b, which the user never touched
```

Fix in the model (`Fixed = TRUE`): do not write while `hasHydrated` is false, remember that the state is dirty, and write the merged state when hydration ends. The invariants then hold. It makes the click lose to the persisted value on screen, but screen and storage agree and `b` survives; whether a click should win over the persisted value is a design choice for the maintainers. This fix is checked in the model, not in zustand's code.

### 2. `clearStorage()` or `setOptions({ name })` during hydration leaves `hasHydrated()` false for ever

Severity: **medium** (a UI that waits for hydration is stuck on its loading state; the app is otherwise usable).
Upstream: not reported. [#3555](https://github.com/pmndrs/zustand/pull/3555) (closed, merged) added `++hydrationVersion` to `clearStorage()` so that an in-flight read does not write cleared data back. That is what makes the in-flight hydration drop out without finishing. `setOptions` with a new `name` or `storage` bumps the counter the same way.

Counterexample (`ZustandPersistClear`):

1. The page mounts, registers `onFinishHydration(() => setReady(true))` and calls `rehydrate()`. `hasHydrated` is false.
2. Before `getItem` answers, the code calls `persist.clearStorage()`, which bumps `hydrationVersion`.
3. `getItem` answers. Every `.then` of `hydrate()` sees `currentVersion !== hydrationVersion` and returns. The finish listeners are never called and `hasHydrated` stays false. Nothing calls `rehydrate()` again.

The page stays on "loading". Source: `clearStorage`, `setOptions` and the staleness checks in `hydrate()`, `src/middleware/persist.ts`.

Real React (tests 3 and 4), React 18.3.1 and 19.3.1:

```
#   screen: loading a=0 b=0 | hasHydrated(): false
not ok 3 - clearStorage() while hydrating still ends the loading state
#   screen: loading a=0 b=0 | hasHydrated(): false
not ok 4 - setOptions({ name }) while hydrating still ends the loading state
```

Only `clearStorage()` is in the model; `setOptions` is confirmed by test 4 alone. The model's fix lets the dropped hydration still end the loading state.

## Checked, no bug found

`useStore` over `useSyncExternalStore`: after any order of clicks and outside changes, the screen shows the store (React 18 and 19, StrictMode on and off, two clicks and two outside changes). A change between render and subscribe is not missed, as `useSyncExternalStore` checks the snapshot after subscribing. Stale hydrations from a double `rehydrate()` under StrictMode are dropped by `hydrationVersion`: the model finishes with the last read and passes `ScreenIsSaved` for it.

## Not modelled

* The default hydration at store creation (before the first render): React.tla has no tasks owned by the world, [#43](https://github.com/soasme/React.tla/issues/43). Related: [#40](https://github.com/soasme/React.tla/issues/40).
* Object-valued selectors and `getSnapshot` caching (`useStore(s => ({...}))` in v5 loops): TLA+ values have no identity, [#39](https://github.com/soasme/React.tla/issues/39).
* Selectors that read props (zombie children), the server snapshot (`getInitialState`) and hydration mismatch, `migrate`, `partialize`, a custom `merge`, `version`, synchronous storage (`toSyncThenable`), `devtools`, `immer`, `subscribeWithSelector`, listeners that call `setState`.
* A boolean state value fails in the checker after a store change, [#42](https://github.com/soasme/React.tla/issues/42); the models use `0` and `1`.
* Storage writes are immediate; `setItem` in the real storage is asynchronous.

## Rerun

See [examples/zustand/README.md](../../examples/zustand/README.md).

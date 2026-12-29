# react-redux 9.3.3

Project: [reduxjs/react-redux](https://github.com/reduxjs/react-redux), release `v9.3.3` (tagged 2026-12-24), commit `9b118e65713b308298c2fe2b21712893fed1ec5c`. Checked with React.tla 0.2.0 and Manyan 0.38.1 (the CI pins 0.38.0; the results are the same), under React 18 and 19, StrictMode on and off. Real React: 18.3.1 and 19.3.1, jsdom 26, redux 5.0.1.

Files: [examples/react-redux](../../examples/react-redux).

## What was modelled

About 700 lines of the project, chosen because they hold its timing: a store subscription made in a layout effect, a listener list that React subscribes to from passive effects, and a cache written during render.

* `src/hooks/useSelector.ts` (403 lines): `select(state)` with `cache.value`, the snapshot functions that are made again when the selector, the `equalityFn` or the store changes, and `useSyncExternalStore(subscription.addNestedSub, ...)` (`ReduxSelector.tla`).
* `src/components/Provider.tsx` (120 lines) and `src/utils/Subscription.ts` (183 lines): the root subscription, `trySubscribe` and `tryUnsubscribe` with their reference count, `addNestedSub`, `notifyNestedSubs`, `previousState`, a store prop that changes (a new `Subscription`), mount and unmount of listeners, dispatches from outside React and from a layout or a passive effect of a child on mount (`ReduxSubscription.tla`). `useSyncExternalStore` is written out in the model (subscribe effect, then the store re-check of `updateStoreInstance`, a listener that forces a render when its committed value differs), because React.tla's own has no subscribe step.
* A child whose selector reads a prop that its parent holds, with the parent in the same batch and with the prop set in a transition (`ReduxZombie.tla`).

## Invariants

* `ShowsSelection` (`ReduxSelector`): at rest, what a `Panel` shows is the selection of the list its props name, in the store its Provider holds, and as long as that list is.
* `ShowsStore` (`ReduxSubscription`): at rest, each component that selects shows its store's value.
* `NoLeak` (`ReduxSubscription`): at rest, the current subscription holds the store once, with one listener for each mounted component and a reference count of one plus the listeners; every other subscription holds nothing; with Provider unmounted, nothing is subscribed.
* `NoCrash` (`ReduxZombie`): the tree is not removed by a selector that throws.
* `ShowsStore` (`ReduxZombie`): at rest, an `Item` shows the store's data for its id.

Bounds: `ReduxSubscription`: one store swap (two in a separate check), two writes to the stores, an optional second listener that mounts and unmounts twice, one close of Provider, `Bounded(2, 1)`. `ReduxSelector`: two clicks (selector or store), one growth of a list. The checks can fail: `ReduxSubscription` with `Broken = TRUE` (no store re-check after subscribing) violates `ShowsStore`, a mutated cleanup (no `amount--`) violates `NoLeak`, and `ReduxSelector` and `ReduxZombie` fail on the traces below.

## Results

| React | StrictMode | ReduxSelector `Eq="same"` | ReduxSelector `Eq="size"` | ReduxSelectorFixed | ReduxSubscription (also with a dispatch in a layout or passive effect) | ReduxZombie `list` | ReduxZombie `transition` |
|---|---|---|---|---|---|---|---|
| 18 | on, off | no error | `ShowsSelection` violated | no error | no error | no error | `NoCrash` violated (model gap, not a bug) |
| 19 | on, off | no error | `ShowsSelection` violated | no error | no error | no error | `NoCrash` violated (model gap, not a bug) |

## Bugs

### 1. A new selector, or a new store, with a non-identity `equalityFn` shows the previous selector's value

Severity: **medium** (wrong data on screen until the selected value changes again; it needs an `equalityFn` that calls two different selections equal, such as comparing lengths, and a selector or store that changes).
Upstream: not reported upstream (searched `reduxjs/react-redux` issues and PRs for `equalityFn`, selector change, Provider store change, stale value). react-redux 8.1.3 (`useSyncExternalStoreWithSelector`) behaves the same on the same tests, so it is older than 9.3. Related, closed: [#1412](https://github.com/reduxjs/react-redux/issues/1412) (return the previous selection when `equalityFn` passes), [#2430](https://github.com/reduxjs/react-redux/pull/2430) (made `useSelector` cheaper per render and dropped `use-sync-external-store`).

Counterexample (`ReduxSelector`, `Eq = "size"`):

1. `<Panel listId="a">` renders with `useSelector(s => s.lists[listId], (a, b) => a.length === b.length)`. It selects list `a` (two items) and commits. `cache.value` is list `a`.
2. A click changes `listId` to `b`, which also has two items. `useSelector` sees a new selector and makes new snapshot functions. They have no memo, so `select` uses `cache.value`, the array of list `a`, and calls `equalityFn(listA, listB)`. The lengths are equal, so it returns list `a`.

The screen shows the items of `a` under `listId="b"`. A new store in `<Provider store>` does the same: the new store's list is "equal" to the old store's value, so the old store's array stays on screen. It stays until the length of the selected list changes. Source: `createSnapshotFunctions`, `select`, in `src/hooks/useSelector.ts`: `const previous = hasMemo ? memoizedSelection : cache.value`, then `equalityFn(previous, selection)`.

Real React (`repro.test.mjs`, tests 1 and 2, and again with StrictMode), React 18.3.1 and 19.3.1, both fail the same way:

```
$ cd examples/react-redux && npm run react:19 && npm test
not ok 1 - strict=false: bug 1a: a new listId with an equalityFn on length shows the new list
    the screen shows: b: a1,a2
not ok 2 - strict=false: bug 1b: a new store in Provider with an equalityFn on length shows the new store's list
    the screen shows: a: one-1,one-2
```

Controls that pass: the default `equalityFn` (`===`) shows the new list; the same selector with a lossy `equalityFn` shows a push that changes the length; `key={listId}` on `Panel` remounts it and shows the new list (a workaround).

Fix in the model (`Keep = TRUE`, `ReduxSelectorFixed`): use `cache.value` only when the selector, the `equalityFn` and the store are those that wrote it. The invariant then holds. In the code that is a field next to `cache.value` that records which snapshot functions wrote it. This is checked in the model, not in react-redux's code.

Not modelled: the same cache also receives the value of a render that React drops (a transition that is replaced), because `useSelector` writes it during the render. The model writes the cache at commit, so it cannot show that. React.tla cannot let a render write the world, [#96](https://github.com/soasme/React.tla/issues/96).

## Checked, no bug found

* The Subscription tree (`ReduxSubscription`): in every order of up to two writes (from outside React, from a click, and from a layout or a passive effect of a child that mounts), one store swap (two in a wider check), a second listener that mounts and unmounts, a close of Provider, and StrictMode's extra setup and cleanup, every listener shows its store and no subscription leaks: the store has one listener, the old subscription is released, and nothing stays after unmount. This holds because `useSyncExternalStore` checks the snapshot after it subscribes (`updateStoreInstance`): a write that falls in the window between Provider's layout effect and the children's passive subscription (or after Provider's cleanup and before a child resubscribes to the new `Subscription`) is dropped by the old or empty subscription, and the check finds it. With `Broken = TRUE` the model drops that check and `ShowsStore` fails, so the check carries the guarantee, not the `Subscription` alone.
* Parent and child both select (zombie child): when a parent that selects renders the child only while the item exists, a removal renders the parent first and the child is gone (`ReduxZombie` `list`; real test "ReduxZombie list").
* Real-React fuzz, not kept in the repo: 1500 random sequences of dispatches (in an act, after a timer), store swaps, `serverState` changes, selector changes, toggling a child, `connect`-ed parent and children whose `mapStateToProps` throws on a removed item, a transition beside a dispatch, with StrictMode on and half of the time, on React 18.3.1 and 19.3.1: the screen always showed the store, the store had one listener while Provider was mounted, and none after unmount.

### The model's zombie finding is a model gap, not a bug

`ReduxZombie` with `Mode = "transition"` violates `NoCrash`: a click does `startTransition(() => setId(2)); dispatch(remove(1))`; the store change renders `Item` alone in the sync lane with the old `id`, its selector throws, and React.tla removes the tree. In real React the same test shows `item 2 two`: React renders again after the error with every pending lane, the transition included, so the child gets `id = 2` (`repro.test.mjs`, "ReduxZombie transition", React 18.3.1 and 19.3.1). The model retries with the same lanes only. So this violation is a model mistake and not a react-redux bug; it is filed as [React.tla#119](https://github.com/soasme/React.tla/issues/119). A child whose prop stays stale (the `id` does not change while the item is removed) does crash in real React, as in any selector that reads a missing item (control test).

## Not modelled

* `connect` (`src/components/connect.tsx`, 1047 lines): its nested `Subscription`, `checkForUpdates`, `renderIsScheduled`, and `childPropsFromStoreUpdate`. Only the real-React fuzz above covered it, and it found nothing.
* The order of the listeners in `notifyNestedSubs` (children subscribe before parents, because passive effects run child first): the model tells every listener of a notification in one step. The updates are in the same lane, and React renders top-down.
* A dispatch during render: React.tla's `Render` cannot write the world, [#96](https://github.com/soasme/React.tla/issues/96).
* How `getSnapshot` reads the value of the last render: the model takes it from a layout effect of a child (`shown`), since `Do` cannot read the render's value ([#70](https://github.com/soasme/React.tla/issues/70), [#101](https://github.com/soasme/React.tla/issues/101)).
* Updates from outside React are in the default lane in the model, and `useSyncExternalStore` makes them sync lane in React: [#103](https://github.com/soasme/React.tla/issues/103). `ReduxZombie` with a built-in `UseSyncExternalStore` whose snapshot reads a prop, and a transition, does not finish under the checker: [#120](https://github.com/soasme/React.tla/issues/120) (so there is no guarded variant of `Mode = "transition"`).
* The server snapshot and hydration, the dev-mode stability and identity checks, `useStore`, `useDispatch`, `batch` (a no-op), `serverState`, and the `context` prop.

## Rerun

See [examples/react-redux/README.md](../../examples/react-redux/README.md).

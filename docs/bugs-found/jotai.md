# jotai 3.1.1

Project: [pmndrs/jotai](https://github.com/pmndrs/jotai), tag `v3.1.1`, sha
`438018aa697910860849257e12ee58f4e3a973df`. The repros use the published
`jotai@3.1.1` from npm. Checked with Manyan 0.38.0, React.tla 0.2.0, React 18.3.1
and 19.3.1, jsdom, `act`. Files: [examples/jotai](../../examples/jotai).

## What was modelled

* `src/react/useAtomValueRaw.ts` for a plain atom value (`JotaiAtomValue.tla`):
  the `useReducer` state `[value, store, atom, subscribe]`, the subscribe effect,
  the check after `store.sub` and the `forceRerender` flag, with the store
  written at any step, between the render and the effect included.
* `src/react/continuablePromise.ts` and `useAtomValue.ts` for atoms that hold a
  promise (`JotaiSuspense.tla`): the module-level `WeakMap` of continuable
  promises, abort handlers registered per store, two `<Suspense>` boundaries
  with one store each, promises settling in any order, an atom changing once.

Each model ran on React 18 and 19, StrictMode on and off (16 runs,
`examples/jotai/run.sh`). Bounds: `JotaiAtomValue`: at most 2 store writes,
values 1..3. `JotaiSuspense`: two stores, one write per store, promises P and Q.

## Invariants

* `ShowsStoreValue`: when React is quiescent, the screen shows what the store
  holds. Holds. It fails when the check after `store.sub` is removed
  (`Broken = TRUE`), so it can fail.
* `OneListener`: when quiescent, one store subscription per mounted component.
  Holds.
* `NoStuckFallback`: when a store's current promise has settled and React is
  quiescent, that store's component is on screen and not its fallback. Violated.

## Bug 1: a suspended component stays on its fallback when the atom's promise is shared by two stores (medium)

Severity: medium (stuck UI until an unrelated promise settles; narrow trigger).

`createContinuablePromise` caches the promise it throws to Suspense in a
module-level `WeakMap` keyed by the atom's promise only, and registers the abort
handler that lets it follow the atom to a newer promise in the store of whoever
created it first. If two stores hold the same promise (a request cache, a
module-level promise, two `<Provider>`s), they share one continuable promise that
follows the first store's atom.

Counterexample (`manyan JotaiSuspense.tla`, exit 12):

1. Both stores' atom `a` is `src === 1 ? P : Q`. Both components suspend on the
   shared continuable promise of P, made for store 1.
2. `store1.set(src, 2)`: store 1 aborts P and its handler makes the shared
   continuable promise follow Q.
3. P settles. Store 2's atom still holds P, but the continuable promise it
   throws follows Q, which is pending, so store 2's boundary shows its fallback.

The other side also fails: `store2.set(src, 2)` and Q settles, while P (held by
store 1) never settles. Store 2 has not subscribed, since its component never
mounted, and store 2 has no handler, so nothing moves it to Q.

Real React (`repro.test.mjs`, `npm test` after `npm run react:18` / `react:19`),
both orders fail on 18.3.1 and 19.3.1, StrictMode on and off, with the control
(one store, same steps) passing:

```
not ok 1 - strict=false: store 2 holds a settled promise but stays suspended
  error: 'store 2 holds P, and P is settled: fallback1,fallback2'
not ok 2 - strict=false: store 2 holds a settled promise Q but stays suspended
  actual: 'fallback1,fallback2'
ok 3 - strict=false: control, one store recovers
ok 4 - strict=false: the stuck store recovers once P settles
```

The page recovers when the stale promise settles, so the stuck state is
permanent only if that promise never settles (an aborted or hung request).

Model of the fix: key the cache by store and promise (`Fixed = TRUE` passes on
all four configurations).

Upstream status: not reported upstream. Searched `pmndrs/jotai` issues and PRs
for the continuable promise, shared promises and several stores. Related but
different: [#2713](https://github.com/pmndrs/jotai/pull/2713) (reusing a
continuable promise loses dependencies).

## Checked, no bug found

`checked.test.mjs` passes on React 18 and 19, StrictMode on and off: a store
write from a child's effect before the parent subscribes; an async atom whose
newer promise settles before the older one; a resolved atom replaced by a pending
one twice; swapping the atom prop while the store changes; writes from a layout
effect; unmount, write, remount; an async atom changed inside a transition.
The sync path model finds nothing: the check after `store.sub` covers a write
between render and effect.

## Not modelled

`atomWithStorage` hydration (`onMount` reading storage, storage events), derived
atoms and dependency tracking, `useAtom` and `useSetAtom`, promise rejection,
changing the atom or store prop, `Provider`, abort of promises on unmount, and
`<Activity>`. React.tla gaps met, filed as enhancements:
[#52](https://github.com/soasme/React.tla/issues/52) (a reducer that reads the
world), [#53](https://github.com/soasme/React.tla/issues/53) (`Suspend` naming
its promise); and already open: #46 (render-phase side effects, used by the
continuable-promise cache), #37 (`InitState` reading the world).
In `JotaiAtomValue` the reducer's `store.get` is approximated by the value the
store had when the listener fired.

## Rerun

```sh
cd examples/jotai
manyan -add https://github.com/soasme/React.tla
./run.sh
npm install && npm run react:19 && npm test   # and react:18
```

# TanStack Virtual: @tanstack/react-virtual 3.15.5

**Project:** [TanStack/virtual](https://github.com/TanStack/virtual), tag `@tanstack/react-virtual@3.15.5` (the latest release; it uses `@tanstack/virtual-core` 3.22.3), commit `8235608ec222a82bb2a990f6c56f0e7ffcc15a2d`. Read only; nothing was posted to the project.

**Result:** 1 bug (medium), reproduced with the published `@tanstack/react-virtual@3.15.5` in real React 18.3.1 and 19.3.1, with and without `<StrictMode>`. Not reported upstream. The other parts of the hook that were read or tested (below) showed no bug; most of them were not modelled.

Model and tests: [`examples/tanstack-virtual/`](../../examples/tanstack-virtual/). Model by React.tla 0.2.0, checked with Manyan 0.38.1 and TLC 1.8.0.

## What was modelled

One slice, the **follow-on-append decision** of `useVirtualizer` with `anchorTo: 'end'` and `followOnAppend: true` (`packages/react-virtual/src/index.tsx`, `packages/virtual-core/src/index.ts`):

- `useVirtualizerBase` calls `instance.setOptions(...)` in the body of the hook, that is, while React renders. In `setOptions`, when the count changed and the list is at its end, the call stores `pendingScrollAnchor = { kind: 'follow' }` on the instance. A render that decides nothing leaves the field as it is.
- the layout effect `useIsomorphicLayoutEffect(() => instance._willUpdate())` has no dependency array, so it runs at every commit. `_willUpdate` reads `pendingScrollAnchor`, clears it, and for a follow calls `scrollToEnd`.
- the app: a `List` with the virtualizer, a button that appends a row inside `startTransition`, and a sibling after the list that suspends until the data of the new count arrives (so React keeps the old screen and drops the transition's render); the user scrolls to and away from the end, and each scroll re-renders the list (`maybeNotify` finds `isScrolling` changed and calls the `useReducer` dispatch).

The instance and the scroll element are the world: `opt` (`options.count`), `pend` (`pendingScrollAnchor`), `atEnd` (`isAtEnd`), `shown` (the count of the last commit), and two flags that record a follow that ran in the wrong place.

React.tla's `Render` cannot write the world (gap: [#96](https://github.com/soasme/React.tla/issues/96)), so a render pass that React may drop is an `Env` step (`RenderPass`), enabled for the count of the pending transition. A commit of count *c* applies the same step first when the instance holds another count, as a render of *c* always precedes its commit. That approximation is the model's, not React's; the real-React test is what confirms it.

## Invariants

Checked in every state, bounds: 2 mounts, no tasks, up to 2 scroll events, one append.

| invariant | in words |
|---|---|
| `NoYankWithoutAppend` | the list is never scrolled to its end by a follow at a commit that showed no new row |
| `FollowOnlyAtEnd` | a follow never runs while the user is not at the end of the list |

Both are violated by the model of the unfixed code, so neither is vacuous.

## Runs

`examples/tanstack-virtual/run.sh`; exit 12 is a violation, 0 is a pass:

| invariant | project's code (`Fixed = FALSE`), React 18 and 19, StrictMode on and off | with the repair (`Fixed = TRUE`) |
|---|---|---|
| `NoYankWithoutAppend` | violated, 4 of 4 (24 to 47 distinct states when the search stopped) | holds, 4 of 4 (85 to 100 distinct states, no state left) |
| `FollowOnlyAtEnd` | violated, 4 of 4 | holds, 4 of 4 |

The model does not use anything that differs between React 18 and 19; the tests on real React cover both.

## Bugs

### 1. A follow decided by a render that React dropped scrolls the list to its end later

*Invariants `NoYankWithoutAppend` and `FollowOnlyAtEnd`. Severity: **medium** (the position of a list is changed against the user's scroll; no data is lost; it needs `anchorTo: 'end'`, `followOnAppend` and a render that React drops, such as a transition that suspends).*

Counterexample, in React terms (the model's trace has six states):

1. The list shows 10 rows and the user is at the end.
2. The app calls `startTransition(() => setCount(11))`. React renders `List` with `count: 11`: `useVirtualizerBase` calls `instance.setOptions`, which sees the count grow while the list is at its end and sets `pendingScrollAnchor = { kind: 'follow' }`. The sibling after it suspends, so React does not commit and the screen keeps 10 rows.
3. The user scrolls up. The scroll listener makes `List` render again, urgently, for the 10 rows that are on screen: `setOptions` runs with `count: 10`. The count went down, so it decides no follow, and it leaves `pendingScrollAnchor` as it was.
4. That render commits. `_willUpdate` runs at every commit, takes the `'follow'` that the dropped render wrote, and calls `scrollToEnd`. The user, who was at the middle of the list, is thrown to the end, with no row appended.

Real React, test `a follow decided by a render React dropped scrolls the list to its end`: the list is 10 rows (20px each) in a 100px element; the user scrolls to 100, the transition is started and its sibling suspends, the user scrolls to 80. The asserted state: 10 rows on screen and `scrollTop` 100 (the control without the transition keeps 80). Passes on React 18.3.1 and 19.3.1, StrictMode on and off. Controls that pass: an append that commits while the user is at the end follows to the new end (120); a dropped render for a user who was never at the end moves nobody (the follow is only decided when the list is at its end).

```sh
cd examples/tanstack-virtual/repro && npm run install:all && npm test
```

Output (React 19, shortened; React 18.3.1 is the same):

```
ok 1 - [React 19.3.1, @tanstack/react-virtual 3.15.5, StrictMode off] a follow decided by a render React dropped scrolls the list to its end
ok 2 - [React 19.3.1, ... StrictMode off] control: without the dropped render the list stays where the user scrolled
ok 3 - [React 19.3.1, ... StrictMode off] control: an append that commits while the user is at the end follows it
ok 4 - [React 19.3.1, ... StrictMode off] control: a dropped append render does not move a user who was never at the end
ok 5 ... ok 8   (the same four, StrictMode on)
ok 9 - [React 19.3.1, ... StrictMode off] control: unmount removes the scroll listeners and disconnects the ResizeObservers
ok 10 - (StrictMode on)
# tests 10
# pass 10
# fail 0
```

Upstream: **not reported upstream.** Searched `TanStack/virtual` issues and pull requests (open and closed) for `pendingScrollAnchor`, `followOnAppend`, `startTransition`, `useTransition`, `Suspense`, "concurrent render setOptions", "discarded render", "abandoned render" and "setOptions during render". Nothing describes a dropped render leaving a follow behind. Related, and open: [#1259](https://github.com/TanStack/virtual/pull/1259) (subscribe through `useSyncExternalStore`) and [#1296](https://github.com/TanStack/virtual/pull/1296) (`useVirtualizerState`) change how React reads the instance, not what `setOptions` writes during render. The code comment in `_willUpdate` ("a scroll event between it and this commit (a concurrent render) can have changed that") shows that renders that React separates from their commit are known to the maintainers.

Model fix: a render of `setOptions` that decides no follow clears `pendingScrollAnchor` (`Fixed = TRUE`). A fix in the project would be to leave the decision to the commit, in `_willUpdate`, or to clear the field in the render that decides nothing. Not applied to the project's code.

## Checked, no bug found

- **Cleanup on unmount** (real React only, not modelled): after `unmount()` no scroll listener remains on the scroll element and no element is observed by a `ResizeObserver`, with and without `<StrictMode>` (test `control: unmount removes ...`). The reset timer of the scroll observer is cancelled in the cleanup of `observeOffset`.
- **StrictMode** (modelled): the double render and the effect replay do not change the result of bug 1; the counts of states are given above.
- **Re-attach after StrictMode's cleanup** (read only): `_willUpdate` re-observes `elementsCache` when it attaches again.

## Not modelled

Most of `virtual-core`: the measurements and `measureElement` through a real `ResizeObserver` (`resizeItem`, `itemSizeCache`, `_remountedNodes`), the visible range and overscan, `scrollToIndex` and its reconcile loop (smooth scrolling, `scrollState`, `pendingWrite` read-backs), the prepend anchor (`kind: 'anchor'`) when `getItemKey` or `paddingStart` changes, count changes without `anchorTo: 'end'`, the iOS and WebKit wheel holds, `directDomUpdates`, `useWindowVirtualizer`, `useCachedMeasurements`, lanes and the scroll element changing between renders. The scroll element, its `scrollTop` clamping and the browser's scroll events are not React and are not in React.tla; the test harness gives jsdom a stand-in for each (the file `harness.mjs` says how). The model has one list and one append.

## Gaps in React.tla

- [#96](https://github.com/soasme/React.tla/issues/96): `Render` cannot write the world, so a render that React may drop and that mutates an outside object (here `setOptions` in the body of a hook) needs a hand-written `Env` step.
- Related, already open: [#91](https://github.com/soasme/React.tla/issues/91) (offer an event when the world says so; the scroll listener is offered as an event of `List` at all times).

## How to rerun

```sh
pip install manyan                              # 0.38.x
cd examples/tanstack-virtual
manyan -DTLA-Library=../../modules -noGenerateSpecTE FollowOnAppend.tla        # violation, exit 12
manyan -DTLA-Library=../../modules -noGenerateSpecTE FollowOnAppendFixed.tla   # holds, exit 0
./run.sh                                        # every invariant, React 18 and 19, StrictMode on and off
cd repro && npm run install:all && npm test     # real React 18.3.1 and 19.3.1
```

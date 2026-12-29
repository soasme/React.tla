# react-infinite-scroll-component 7.2.1

**Project:** [ankeetmaini/react-infinite-scroll-component](https://github.com/ankeetmaini/react-infinite-scroll-component), tag `v7.2.1`, commit `8f5ee8c782e9542009c53d3cf09a4e548c4660d5` (the latest release; the 7.x rewrite to a function component with an `IntersectionObserver` sentinel). Read only; nothing was posted to the project.

**Result:** 9 bugs, all reproduced with the published `react-infinite-scroll-component@7.2.1` in real React 18.3.1 and 19.3.1, StrictMode on and off. Two are medium, seven low. Bugs 1 to 8 were found by the checker; bug 9 was found by reading the code and confirmed by a test (the model cannot express it, see "Not modelled"). Five have an open upstream issue or PR, the rest are not reported.

Model and tests: [`examples/react-infinite-scroll-component/`](../../examples/react-infinite-scroll-component/). Models by React.tla 0.2.0 (main at `c0bfa51`), checked with Manyan 0.38.1 (the repository's CI pins 0.38.0, which was not installed here) and, for the six specs that `tlasm.json` lists, TLC 1.8.0 as CI runs it.

The task named a throttled scroll listener; version 7.2.1 has none. Scrolling is seen through an `IntersectionObserver`, and the only scroll listener is the `onScroll` passthrough (a `setTimeout` per event).

## What was modelled

From `src/index.tsx` at the tag (the same code is in `src/useInfiniteScroll.ts`; lines in the models are those of `index.tsx`):

- Effect 2a (`actionTriggeredRef.current = false; setShowLoader(false)` on every change of `dataLength`) and Effect 2b (the observer on the sentinel, made when `hasMore`, `scrollThreshold`, `inverse`, `height` or the scrollable node change, and `disconnect()`ed in the cleanup), the observer callback that reads the first entry, sets the guard, shows the loader and calls `next()`, and the loader condition.
- The app: `dataLength` and `hasMore` as state of a parent, `next()` as a request that the server answers with a page that moves the sentinel out of view, a page after which it is still in view, a failure (nothing added) or an empty last page; removing an item; changing `hasMore`.
- The browser: the sentinel in view or not (the user scrolls), and an `IntersectionObserver` that computes a value when the browser renders, queues an entry only if it differs from the last one of that observer (the first computation always does), and delivers the queue later in one call. These steps are `Env` results, so they can come between a commit and its passive effects.
- Effect 4, pull to refresh: the six native listeners added and removed by the effect (`height` decides whether they are on the container or on `window`), `draggingRef`, the pointer position, `pullToRefreshThresholdBreached`, `refreshFunction` called where the `onEnd` updater sees the last queued value, the real mouse button and whether the pointer is over the container.
- Effect 3, `onScroll`: the listener that starts a `setTimeout` for each event, the cleanup that removes the listener and leaves the timers, the app that stops passing `onScroll` or unmounts the component.

## Invariants

`NoDeadEnd` and `NoStuckSpinner` are checked when React and the browser are idle (`Quiescent`, no entry queued, the observer has computed the current position). The rest are checked in every state or when React is idle.

| invariant | model | in words |
|---|---|---|
| `NoDeadEnd` | `Sentinel` | when idle, if the sentinel is in view and `hasMore` is true, a request is out: nothing else will ever call `next()` (an observer says nothing until the value changes) |
| `NoStuckSpinner` | `Sentinel` | when idle, the loader is on and `hasMore` is true only while a request is out |
| `OneAtATime` | `Sentinel` | `next()` is not called while an earlier call is unanswered |
| `ReleaseTextIsTrue` | `PullRefresh` | "Release to refresh" is shown only while the pointer is held past the threshold |
| `RefreshOnlyPastThreshold` | `PullRefresh` | `refreshFunction` is called only if the pull ended past the threshold |
| `NoDragWithoutButton` | `PullRefresh` | when the button is up, a mouse move does not drag the list |
| `NoCallAfterUnmount` | `OnScroll` | `onScroll` is not called after the component unmounted |
| `NoCallAfterOff` | `OnScroll` | `onScroll` is not called after the app stopped passing it |

Each can fail: all eight are violated below, and with the fixes of the `*Fixed` models they hold.

## Runs

Bounds: `Sentinel` 3 events (scrolls, removed items, `hasMore` changes; 4 for `OneAtATime`) and at most 3 calls of `next()`; `PullRefresh` 4 pointer actions; `OnScroll` 3 events. Exit 12 means violated, 0 holds. Each run is one invariant, on React 18 and 19, StrictMode off and on (`check.sh`); the four combinations give the same result and state count in every run.

| model and settings | invariant | result | distinct states |
|---|---|---|---|
| `Sentinel`, `Outcomes={"short"}` | `NoDeadEnd` | violated | 43 |
| `Sentinel`, `Outcomes={"fail"}` | `NoStuckSpinner` | violated | 23 |
| `Sentinel`, no answers, `MaxEvents=4`, `CanRemove` | `OneAtATime` | violated | 493 |
| `Sentinel`, `Outcomes={"full"}`, no removal | `NoDeadEnd` | violated | 142 |
| `Sentinel`, `Batch=TRUE`, no answers | `NoDeadEnd` | violated | 11 |
| `Sentinel`, `Outcomes={"full"}`, no removal | `NoStuckSpinner`, `OneAtATime` | hold | 299 |
| `SentinelFixed` (observer made again on `dataLength`, `"full"` and `"short"` pages) | `NoDeadEnd` | holds | 768 |
| `PullRefresh`, `HasHeight=FALSE` | `ReleaseTextIsTrue`, `RefreshOnlyPastThreshold` | violated | 40, 46 |
| `PullRefresh`, `HasHeight=TRUE` | `NoDragWithoutButton` | violated | 21 |
| `PullRefresh`, `HasHeight=FALSE` | `NoDragWithoutButton` | holds | 92 |
| `PullRefreshFixed` (`HasHeight=FALSE`, `FixRetract`) | all three | hold | 102 |
| `OnScroll` | `NoCallAfterUnmount`, `NoCallAfterOff` | violated | 49, 52 |
| `OnScrollFixed` | both | hold | 104 |

`Outcomes={"end"}` with `CanToggleMore` finds the same stuck loader as bug 2 (the guard stays set when `hasMore` goes false and true again with the same `dataLength`).

A first version of the model let the sentinel go out and come back in before the browser had computed the position in between. That is the same as a short page (bug 1) and made `Outcomes={"full"}` fail for it alone, so a scroll, and a full page, are now offered only when the observer has computed the last position. `Outcomes={"full"}` still fails, now only through the order commit, entry, passive effect (bug 4). The counterexample of bug 4 replayed in real React only when the commit took longer than the scheduler's slice (see bug 4): the first try, without a slow commit, did not reproduce, and showed that React ran the passive effects in the same task.

## Bugs

### 1. A page that leaves the sentinel in view ends the loading (medium)

The observer is made once and reports a change of value; `dataLength` is not in the deps of Effect 2b on purpose (the comment at `index.tsx:212-216`). After a page lands, Effect 2a only resets the guard. If the sentinel is still inside the root and its margin, the observer has nothing new to say, so `next()` is never called again.

Counterexample (`Sentinel`, `Outcomes={"short"}`, a trace of 12 states): mount; the sentinel is in view; the observer reports it, the guard is set, the loader shows and `next()` is called; the page arrives (`dataLength` 1 to 2), Effect 2a resets the guard and the loader goes; the sentinel is still in view, `hasMore` is true, no request is out, no entry is queued. It stays like that. In an app this is a page shorter than the viewport (a tall window, a short first page, a short `height`): the list stops growing and, with no scrollbar, the user cannot scroll to get an entry. The same happens when the user holds the End key (see upstream).

Real React, `repro`: `a short page leaves the sentinel in view and no next page is ever requested`. After `next()` and a page, a second delivery gives no entry and `next` stays at 1 call; the control (sentinel out and in again) calls it a second time. Chromium shows the rule the harness imitates (`io-semantics.chromium.mjs`: a page added above the sentinel gives no entry while it stays in view).

Upstream: open issue [#429](https://github.com/ankeetmaini/react-infinite-scroll-component/issues/429) ("v7.0 stops working if holding End key": "if I scroll up and then down again it loads again"); open PRs [#430](https://github.com/ankeetmaini/react-infinite-scroll-component/pull/430) ("re-observe sentinel on data load so IO re-fires when still in trigger zone") and [#435](https://github.com/ankeetmaini/react-infinite-scroll-component/pull/435) ("reconnect infinite scroll observer on data change"), neither merged at 7.2.1. `SentinelFixed` is the same change.

### 2. A `next()` that adds nothing leaves the loader on and the guard set (medium)

The guard is released only by a change of `dataLength`. If the request fails, returns an empty page, or the app replaces the list by one of the same length, nothing releases it. The loader (`showLoader && hasMore`) stays on, and `next()` is not called again however the user scrolls, so a failed load cannot be retried by scrolling.

Counterexample (`Sentinel`, `Outcomes={"fail"}`, a trace of 10 states): the sentinel comes into view; the observer reports it, the guard is set, the loader is on, `next()` is called; the request fails (the app adds nothing). `dataLength` is unchanged: loader on, `hasMore` true, no request out, guard set. A variant (`Outcomes={"end"}` with `CanToggleMore`): the last answer is empty and `hasMore` goes false and later true again for the same list.

Real React, `repro`: `a next() that adds nothing (it failed) leaves the loader on and is never called again` (the sentinel leaves and comes back: `next` still at 1 call, the loader on) and `the list is replaced by one of the same length: the loader stays on and next() is never called` (`hasMore` false then true, same `dataLength`).

This is how `dataLength` is documented to work ("Unlocks the next load when it changes"), so it is a limit of the contract more than a slip; there is no way for the app to say "the load ended" other than changing `dataLength`. Upstream: open issue [#165](https://github.com/ankeetmaini/react-infinite-scroll-component/issues/165) ("actionTriggered,showLoader reset"; found by title, its body was not readable from this session) looks related; closed [#109](https://github.com/ankeetmaini/react-infinite-scroll-component/issues/109) ("Does this component supports error handling?") predates 7.0. Not confirmed to be the same.

### 3. A change of `dataLength` while a page is loading lets `next()` run again (low)

Effect 2a resets the guard on any change of `dataLength`, not on the arrival of the page that the guard waits for. If the app removes an item (or refreshes the list) while a request is out, the guard opens. When the sentinel leaves and re-enters the view, `next()` is called a second time before the first request is answered, and the two pages can be appended twice or in the wrong order.

Counterexample (`Sentinel`, `MaxEvents=4`, `CanRemove`, a trace of 17 states): the sentinel in view, `next()` called (`loads` 1, guard set); the app removes an item: `dataLength` changes, Effect 2a resets the guard and the loader; the sentinel leaves and enters the view: an entry, guard open, `next()` called again with `loads` 2.

Real React, `repro`: `removing an item while a page is loading lets next() run a second time`; control: `without the deletion next() is not called while a page is loading`.

Upstream: not reported in this form (closed [#315](https://github.com/ankeetmaini/react-infinite-scroll-component/issues/315) "next being triggered again if I scroll fast" is about the pre-7.0 scroll listener).

### 4. An entry between the commit of a page and its passive effects is dropped (low, narrow window)

The guard is reset in a passive effect, after the commit. If the browser reports the sentinel in view after the page is committed and before Effect 2a runs, the callback sees the old guard and returns; the entry is consumed. Then Effect 2a resets the guard, and the sentinel is in view with no entry to come.

Counterexample (`Sentinel`, `Outcomes={"full"}`, a trace of 17 states): load one page (guard set); the sentinel leaves the view; the next page arrives and commits (`dataLength` 2, the guard not yet reset); the sentinel comes into view, the browser computes and delivers the entry: the guard is set, ignored; Effect 2a resets the guard. `hasMore`, sentinel in view, no request.

The window exists when React yields between the commit and its passive effects: a commit that takes longer than the scheduler's 5 ms slice. A page of a long list can. Real React, `repro`: `an entry delivered between the commit of a page and the reset of the guard is lost` (the layout effect of the app waits 15 ms, as a heavy commit does, and queues the entry as a microtask; React 18.3.1 and 19.3.1, the response is outside `act`); control: `the same entry delivered after the effects runs next()`. Without the delay React runs the passive effects in the same scheduler task and the test finds no bug, which is why the page calls it narrow.

Upstream: not reported; #430 and #435 (bug 1) would cover it, since the observer is made again after the guard is reset and starts with a first entry.

### 5. Only the first entry of a delivery is read (low, narrow window)

The callback is written `([entry]) => ...`. The specification lets an observer hold several entries when two computations happen before the notify task, and delivers them in one call, oldest first. If the oldest says "out of view" and the newest "in view", the sentinel in view is never acted on.

Counterexample (`Sentinel`, `Batch=TRUE`, a trace of 7 states): the observer computes "out" (its first entry), the sentinel comes into view and the observer computes "in", then one call delivers both: the first is read, `next()` is not called. In view, `hasMore`, no request.

Real React, `repro`: `two entries delivered together: only the oldest is read, the sentinel in view is missed`; control: `the same entries delivered one at a time call next()`. The harness delivers the batch as the specification allows; it was not produced in Chromium, where the notify task comes right after the computation. The reverse case (oldest "in", newest "out") calls `next()` for a sentinel that has left.

Upstream: not reported.

### 6. Pulling back above the threshold does not cancel the refresh (low)

`onMove` sets `pullToRefreshThresholdBreached` to true when the pull passes the threshold and never sets it back. A user who pulls past 100 px, thinks better of it and moves back, sees "Release to refresh" at 10 px and refreshes on release.

Counterexample (`PullRefresh`, `HasHeight=FALSE`): press; move to 2 (the threshold); move to 1; release: the flag is still set, "Release" is shown at 1, `refreshFunction` is called after a pull of 1.

Real React, `repro`: `pulling past the threshold and back up still says "Release" and refreshes`; control: `a pull that stays short does not refresh`.

Upstream: not reported.

### 7. With `height`, a release outside the container is not seen (low)

With `height`, the six listeners are on the container. A mouse button released outside it reaches none, so `draggingRef` stays true and the list follows the pointer without the button, and a later mouseup refreshes.

Counterexample (`PullRefresh`, `HasHeight=TRUE`): press inside; the pointer leaves; release outside (no listener); the pointer returns: `dragging` with the button up. Without `height` the listeners are on `window` and the release is seen (the check holds, 92 states).

Real React, `repro`: `releasing the mouse outside the container leaves the pull going` (`transform: translate3d(0px, 140px, 0px)` with no button down, then a mouseup calls `refreshFunction`); control: `without height the release is seen anywhere`.

Upstream: not reported.

### 8. `onScroll` is called after the component unmounted or after the app stopped passing it (low)

Effect 3's listener starts `setTimeout(() => onScroll(e), 0)`, and the cleanup removes the listener but not the timers. A scroll followed by an unmount, or by a render without `onScroll`, still calls the old function.

Counterexample (`OnScroll`): the listener is added; a scroll starts a timer; the component unmounts (or `onScroll` is no longer passed), the cleanup removes the listener; the timer fires and calls `onScroll`.

Real React, `repro`: `onScroll is called after unmount` and `onScroll is called after the app stopped passing it`; control: `onScroll is called once the timer runs, when still mounted`.

Upstream: not reported.

### 9. `refreshFunction` is called inside a state updater (low)

`onEnd` calls `refreshFunction` inside the function passed to `setPullToRefreshThresholdBreached`. An updater has to be pure: StrictMode runs it twice, and React runs it during a render when the fiber already has an update queued (a flick whose move and release arrive before React renders).

Found by reading `index.tsx:322-330`; not found by the checker (an `Apply` cannot touch the world, [#74](https://github.com/soasme/React.tla/issues/74); the lanes of native events cannot be told apart, [#103](https://github.com/soasme/React.tla/issues/103)). Real React, `repro`: `refreshFunction is called twice for one pull` (StrictMode on, React 18.3.1 and 19.3.1; once with StrictMode off) and `a quick pull makes refreshFunction run while React renders, and update the app from there` (React prints "Cannot update a component while rendering a different component" when `refreshFunction` sets state of the app; StrictMode off, the test is skipped with it on because React prints nothing there).

Upstream: open PR [#437](https://github.com/ankeetmaini/react-infinite-scroll-component/pull/437) ("Run pull-to-refresh once in StrictMode").

## Tests

```sh
cd examples/react-infinite-scroll-component/repro
npm run install:all
npm test
```

React 18.3.1: 38 tests, 37 pass, 1 skipped, 0 fail. React 19.3.1: the same. (Each test passes when the bug is reproduced; the `control:` tests pass when the behaviour is right.)

## Not modelled

- The geometry: `scrollThreshold`, `rootMargin`, the root element, `inverse` (the margin goes to the top instead of the bottom). The observer only knows "in view" or "out". A `scrollableTarget` given as an id that is not in the DOM when Effect 2b runs, or an element that is replaced under the same id, leaves the observer on the wrong root (the deps do not change): read, not checked.
- `initialScrollY`, `hasChildren`, the first loader (`!showLoader && !hasChildrenResolved`), `endMessage`, the `style` of the container, `maxPullDownDistance` (the drag limit of 1.5 times the content's height; the tests fake that height), touch events (the tests use mouse events, the code path is the same).
- A page that arrives after unmount (the app's code, not the library's). `next()` after `disconnect()`: the models and the test harness drop entries queued before a disconnect, which the specification does not say and was not established in Chromium, so a `next()` after `hasMore` went false or after unmount is not explored.
- The updater that calls `refreshFunction` (bug 9), as said above.
- `useInfiniteScroll` is not run separately: its guard and observer are the same code as Effects 2a and 2b.

Gaps in React.tla met while modelling: a functional updater with a side effect, already [#74](https://github.com/soasme/React.tla/issues/74); [#102](https://github.com/soasme/React.tla/issues/102) (an `Env` result cannot start a task, so the model keeps the requests in the world and stores `ctx.self` in it); [#103](https://github.com/soasme/React.tla/issues/103) (an `Env` update has no lane, so a discrete and a continuous native event cannot be told apart).

## Rerun

See the README of the example directory. In short, from `examples/react-infinite-scroll-component/`: `manyan -DTLA-Library=../../modules -noGenerateSpecTE Sentinel.tla` (exit 12), `./check.sh Sentinel ...` for the table, and `cd repro && npm run install:all && npm test` for real React.

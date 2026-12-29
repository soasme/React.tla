# react-infinite-scroll-component 7.2.1: the load guard, the sentinel, pull to refresh, `onScroll`

Models of `<InfiniteScroll>` (and `useInfiniteScroll`, which has the same guard and observer code) of
react-infinite-scroll-component 7.2.1: the `actionTriggeredRef` guard that is reset when `dataLength`
changes, the loader, the `IntersectionObserver` on the sentinel, the native listeners of
pull-to-refresh, and the `onScroll` passthrough. The tests replay the counterexamples on the published
package in real React 18 and 19.

The write-up, with the bugs found, is
[`docs/bugs-found/react-infinite-scroll-component.md`](../../docs/bugs-found/react-infinite-scroll-component.md).

| file | what it is |
|---|---|
| `Sentinel.tla`, `.cfg` | guard, loader, observer and server answers; finds bugs 1 to 5 |
| `SentinelFixed.tla`, `.cfg` | the observer is made again when `dataLength` changes (the fix of the open upstream PRs), only full or short pages; the check passes |
| `PullRefresh.tla`, `.cfg` | Effect 4 (touch and mouse listeners, drag refs, `breached`); finds bugs 6 and 7 |
| `PullRefreshFixed.tla`, `.cfg` | the flag is cleared when the pointer moves back (no `height`); the check passes |
| `OnScroll.tla`, `.cfg` | Effect 3, the `onScroll` timer; finds bug 8 |
| `OnScrollFixed.tla`, `.cfg` | the cleanup clears the timers it made; the check passes |
| `check.sh` | runs a model on React 18 and 19, StrictMode on and off, one invariant at a time |
| `repro/` | the tests on real React: `react-18/` and `react-19/` hold the lockfiles |

## Run the model

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38 (`pip install manyan` also works) and Java.
From this directory in a clone of React.tla:

```sh
# Each finds a counterexample: exit status 12, with the trace printed.
manyan -DTLA-Library=../../modules -noGenerateSpecTE Sentinel.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE PullRefresh.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE OnScroll.tla

# With the fixes: exit status 0.
manyan -DTLA-Library=../../modules -noGenerateSpecTE SentinelFixed.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE PullRefreshFixed.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE OnScrollFixed.tla

# A table, one row for each invariant, React version and StrictMode setting.
# Settings of the cfg can be given as key=value. The runs of the page:
./check.sh Sentinel 'Outcomes={"short"}' CanRemove=FALSE CanToggleMore=FALSE   # bug 1: NoDeadEnd
./check.sh Sentinel 'Outcomes={"fail"}' CanRemove=FALSE CanToggleMore=FALSE    # bug 2: NoStuckSpinner
./check.sh Sentinel MaxEvents=4 'Outcomes={}' CanToggleMore=FALSE              # bug 3: OneAtATime
./check.sh Sentinel 'Outcomes={"full"}' CanRemove=FALSE CanToggleMore=FALSE    # bug 4: NoDeadEnd
./check.sh Sentinel 'Outcomes={}' CanRemove=FALSE CanToggleMore=FALSE Batch=TRUE   # bug 5: NoDeadEnd
./check.sh PullRefresh HasHeight=FALSE                                          # bug 6
./check.sh PullRefresh HasHeight=TRUE                                           # bug 7: NoDragWithoutButton
./check.sh OnScroll                                                             # bug 8
```

Constants of the models:

| constant | meaning |
|---|---|
| `ReactMajor`, `StrictMode`, `Trace` | as in React.tla; `check.sh` sets the first two |
| `MaxEvents` | how many scrolls, removed items, `hasMore` changes (`Sentinel`), pointer actions (`PullRefresh`), scrolls, prop changes and unmounts (`OnScroll`) the checker may use |
| `Outcomes` | `Sentinel`: what the server can answer to `next()`: `"full"` (a page that pushes the sentinel out of view), `"short"` (the sentinel is still in view), `"fail"` (nothing is added), `"end"` (nothing is added, `hasMore` flips) |
| `CanRemove`, `CanToggleMore` | `Sentinel`: the app can remove an item (`dataLength` changes without a load); it can change `hasMore` |
| `Batch` | `Sentinel`: the browser can deliver two entries in one callback (two computations before the notify task) |
| `FixObserver` | `Sentinel`: the observer is made again when `dataLength` changes |
| `HasHeight` | `PullRefresh`: the `height` prop is given, so the listeners are on the container, not on `window` |
| `FixRetract` | `PullRefresh`: moving back above the threshold clears the flag |
| `FixTimer` | `OnScroll`: the cleanup clears the timers |

Invariants: `NoDeadEnd`, `NoStuckSpinner`, `OneAtATime` (`Sentinel`); `ReleaseTextIsTrue`,
`RefreshOnlyPastThreshold`, `NoDragWithoutButton` (`PullRefresh`); `NoCallAfterUnmount`,
`NoCallAfterOff` (`OnScroll`). The page explains each.

## Run the tests on real React

You need Node 22 or later.

```sh
cd examples/react-infinite-scroll-component/repro
npm run install:all     # npm ci in react-18/ (React 18.3.1) and react-19/ (React 19.3.1)
npm test                # runs the tests on both
```

Or one version: `npm run test:18`, `npm run test:19`. 38 tests for each React version (one is skipped
in StrictMode, see the page). They use `react-infinite-scroll-component@7.2.1` from npm, jsdom,
`@testing-library/react`, and `repro/harness.mjs`, an `IntersectionObserver` that follows the rules of
the specification (an entry only when the value changed since the observer last computed it; the
first computation always gives one; entries are delivered later, all that are queued in one call) and
that reports when the test says the browser renders.

A test **passes when the bug is reproduced**: it asserts the wrong behaviour and says so in its
message, so the suite is green while the bug exists and goes red when the package fixes it. The tests
named `control:` run the same steps without the cause and show the correct behaviour.

`repro/io-semantics.chromium.mjs` checks, in the Chromium that Playwright installs, the rule of the
browser that bug 1 depends on and that the harness imitates: no new entry while the value of a target
is unchanged, also when the page grows above it. It is not part of `npm test`:

```sh
cd repro && NODE_PATH=$(npm root -g) node io-semantics.chromium.mjs
```

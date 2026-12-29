# react-intersection-observer 11.0.1: observers, `useInView`, `useOnInView`, `<InView>`

A model of how react-intersection-observer keeps its shared `IntersectionObserver`s
(`observe.ts`), how the ref callback of `useInView` and `useOnInView` starts and
stops observing (`useIntersectionObserverRef.ts`, `useInView.tsx`), and how the
`<InView>` class does the same (`InView.tsx`), with tests that replay the
counterexamples on the published package in real React 18 and 19.

The write-up, with the bugs found, is
[`docs/bugs-found/react-intersection-observer.md`](../../docs/bugs-found/react-intersection-observer.md).

| file | what it is |
|---|---|
| `ObserveLib.tla` | the part that is not React: `observerMap` and the browser's `IntersectionObserver` (queue, delivery) |
| `UseInView.tla`, `UseInView.cfg` | `useInView` and the ref callback it shares with `useOnInView`; the check finds bugs 1, 3 and 5 |
| `UseInViewShared.tla`, `.cfg` | the same, with a second hook on the same element; finds bug 4 |
| `UseInViewFixed.tla`, `.cfg` | the same with the fixes for bugs 1, 3 and 5 switched on; the check passes |
| `InViewClass.tla`, `.cfg` | the `<InView>` class component; finds bugs 2 and 5 |
| `InViewClassFixed.tla`, `.cfg` | the same with the fix for bug 2 switched on (StrictMode off); the check passes |
| `check.sh` | runs a model on React 18 and 19, StrictMode on and off, one invariant at a time |
| `repro/` | the tests on real React: `react-18/` and `react-19/` hold the lockfiles |

## Run the model

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38 (`pip install manyan` also works) and Java.
From this directory in a clone of React.tla:

```sh
# Finds a counterexample: exit status 12, with the trace printed.
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInView.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInViewShared.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE InViewClass.tla

# With the fixes: exit status 0.
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInViewFixed.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE InViewClassFixed.tla

# A table, one row for each invariant, React version and StrictMode setting.
./check.sh UseInView                      # exit 12: violated, 0: holds
./check.sh UseInView TriggerOnce=FALSE    # settings of the cfg can be given as key=value
./check.sh InViewClass MaxEvents=1        # only a scroll: StrictMode alone makes triggerOnce fire twice
```

Constants of the models:

| constant | meaning |
|---|---|
| `ReactMajor`, `StrictMode`, `Trace` | as in React.tla; the table above of `check.sh` sets the first two |
| `MaxEvents` | how many scrolls, option changes, skips and mounts the checker may use (3; the check ends in 10 s to 3 min) |
| `TriggerOnce` | `triggerOnce` of every hook or `<InView>` |
| `InitialInView` | `initialInView`: `"true"`, `"false"` or `"undefined"` (not given) |
| `FixOnce`, `FixRepeat` | `UseInView`: the hook does not observe again an element it stopped observing for `triggerOnce`; it ignores an entry whose value it already has |
| `SharedEl` | `UseInView`: the second hook observes the first hook's element |
| `InlineArray`, `FixCompare`, `CanSkip` | `InViewClass`: `threshold={[0, 1]}` is written in the JSX (a new array in every render of the parent); `componentDidUpdate` compares the contents of the array; the app can switch `skip` |

`CONSTRAINT Small == Bounded(3, 6)` allows 3 mounts of each component and 6 tasks in
flight.

Invariants: `ShowsWhatIsInView`, `FiresOnce`, `NoRepeatedOnChange`, `NoLeak`; the
page explains each.

## Run the tests on real React

You need Node 22 or later.

```sh
cd examples/react-intersection-observer/repro
npm run install:all     # npm ci in react-18/ (React 18.3.1) and react-19/ (React 19.3.1)
npm test                # runs the tests on both
```

Or one version: `npm run test:18`, `npm run test:19`. 29 tests for each React version: 25 in
`react-intersection-observer.repro.test.mjs` (the tests that use React run with and without
`<StrictMode>`), and 4 in `timing.test.mjs` (bug 5, which needs React's own scheduler). The tests use `react-intersection-observer@11.0.1` from
npm, jsdom, `@testing-library/react`, and `repro/harness.mjs`, an
`IntersectionObserver` that follows the rules of the specification and reports when
the test says the browser renders.

A test **passes when the bug is reproduced**: it asserts the wrong behaviour and says
so in its message, so the suite is green while the bug exists and goes red when the
package fixes it. The tests named `control:` run the same steps without the cause and
show the correct behaviour.

`repro/io-semantics.chromium.mjs` checks, in the Chromium that Playwright installs,
the one rule of the browser that bug 4 depends on and that the harness imitates:
`observe()` on a target the observer already has gives no new entry. It is not part
of `npm test`:

```sh
cd repro && NODE_PATH=$(npm root -g) node io-semantics.chromium.mjs
```

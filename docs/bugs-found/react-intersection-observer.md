# react-intersection-observer 11.0.1

**Project:** [thebuilder/react-intersection-observer](https://github.com/thebuilder/react-intersection-observer), tag `v11.0.1`, commit `aa231b3a23ec000db0edb434693f9661ff422970` (the latest release). Read only; nothing was posted to the project.

**Result:** 5 bugs, all reproduced with the published `react-intersection-observer@11.0.1` in real React 18.3.1 and 19.3.1. Two are medium, three low. None is reported upstream. The shared observer cache itself (observe, unobserve, one observer for several elements) has no bug within the bounds checked.

Model and tests: [`examples/react-intersection-observer/`](../../examples/react-intersection-observer/). Models by React.tla 0.2.0 (main at `6544c74`), checked with Manyan 0.38.1 (the repository's CI pins 0.38.0, which was not installed here) and, for the five specs that `tlasm.json` lists, TLC 1.8.0 as CI runs it.

## What was modelled

From `packages/react-intersection-observer/src/` at the tag (lines in the model are those of the tag):

- `observe.ts` (`observe`, `optionsToId`, `createObserver`): the module-level `observerMap` that gives subscribers with the same options one `IntersectionObserver`, the per-element callback lists, the unobserve function with its "last callback of the element, last element of the observer" disconnects, and the copy of the callback list made before delivery.
- `useIntersectionObserverRef.ts`: the ref callback `setRef` that `useInView` and `useOnInView` share: `observerStateRef` (`node`, `stop`, `owner`), the early returns, `skip`, `triggerOnce`'s `stopObserving`, and, on React 19, the cleanup it returns (and `ref(null)` when it returns none).
- `useInView.tsx`: `lastInViewRef`, the "ignore the very first false" rule, `useState({ inView })`, `onChange`, the wrapper ref callback with `refState`, and the layout effect that resets after the element goes away.
- `InView.tsx`: the class: `handleNode`, `componentDidMount`, `componentDidUpdate` with its list of options compared by `!==`, `componentWillUnmount`, `handleChange`, with function children.
- The browser under it: `IntersectionObserver` as the specification has it. `observe()` on a target the observer has does nothing; each observer compares what is true for a target with the value it last computed when the browser renders, and queues an entry if they differ; entries are delivered later, in order, also after `unobserve`. Real Chromium shows the first rule (`repro/io-semantics.chromium.mjs`).
- The page: two elements (each in view or not, scrolling by itself), options that the app changes (`threshold` or `rootMargin` as one of two values, `skip`), a hook or `<InView>` that mounts and unmounts, a parent that re-renders. `triggerOnce` and `initialInView` (`true`, `false`, not given) are constants of the check.

## Invariants

`ShowsWhatIsInView` is checked when React and the browser are idle (`Quiescent /\ tasks = <<>>`), `NoLeak` when React is idle (`Quiescent`), the other two in every state:

| invariant | in words |
|---|---|
| `ShowsWhatIsInView` | a hook (or `<InView>`) that is not skipped shows what the page shows; with `triggerOnce`, once it has stopped observing because the element was in view, it shows in view |
| `FiresOnce` | with `triggerOnce`, `onChange(true)` is called at most once for an instance |
| `NoRepeatedOnChange` | `onChange` ("call this function whenever the in view state changes") is never called twice in a row with the same value |
| `NoLeak` | every callback in `observerMap` belongs to a component that is on the page (a component that unmounted left nothing behind) |

Each can fail: the first three are violated below, and `NoLeak` fails when `stopObserving` is changed to not call `destroyObserver()` (tried once on a copy, it fails in 12 states).

## Runs

Bounds: 3 events (scrolls, option changes, skip, mounts), 3 mounts of each component, 6 tasks in flight (`Bounded(3, 6)`), one or two hooks. Exit 12 means violated, 0 holds. Each run is one invariant, on React 18 and 19, StrictMode off and on (`check.sh`).

| model | `triggerOnce` | invariant | React 18 and 19, StrictMode off and on |
|---|---|---|---|
| `UseInView` | yes | `ShowsWhatIsInView` | violated in all 4 (36,000 to 61,000 states when it stops) |
| `UseInView` | yes | `FiresOnce` | violated in all 4 |
| `UseInView` | yes or no | `NoRepeatedOnChange` | violated in all 4 |
| `UseInView` | no | `ShowsWhatIsInView`, `FiresOnce` | hold in all 4 (48,000 to 315,000 states, no state left) |
| `UseInView` | yes or no | `NoLeak` | holds in all 4 (49,000 to 315,000 states) |
| `UseInView`, only scrolls (`MaxEvents=1`) | yes | `FiresOnce`, `NoRepeatedOnChange` | hold, except violated on React 19 with StrictMode on (bug 5) |
| `UseInViewShared` (a second hook on the first hook's element) | no | `ShowsWhatIsInView` | violated in all 4 |
| `InViewClass` | yes | `NoRepeatedOnChange`, `FiresOnce`, `ShowsWhatIsInView` | violated in all 4 |
| `InViewClass` | no | `NoRepeatedOnChange` | violated in all 4 |
| `InViewClass` | no | `FiresOnce`, `ShowsWhatIsInView` | hold in all 4 (14,000 to 105,000 states) |
| `InViewClass` | yes or no | `NoLeak` | holds in all 4 |
| `InViewClass`, only scrolls (`MaxEvents=1`) | yes | `FiresOnce`, `NoRepeatedOnChange` | hold with StrictMode off; violated with it on, React 18 and 19 (bug 5) |

The numbers are for `initialInView` not given; `"false"` and `"true"` give the same results (`UseInView` with `triggerOnce` and `initialInView: true` on React 19 with StrictMode off was rerun alone: violated).

With the fixes switched on (below), the hook passes all four invariants for `initialInView` of `"undefined"`, `"false"` and `"true"`, `triggerOnce` on and off, React 18 and 19, StrictMode off and on (`UseInViewFixed`, 42,000 to 229,000 states, no state left; 96 runs). The fixed class passes on React 18 and 19 with StrictMode off (`InViewClassFixed`, 3,136 states); with StrictMode on it still fails, because of bug 5, which that fix does not touch.

## Bugs

### 1. `triggerOnce` is forgotten when an option changes

*Invariants `FiresOnce`, `ShowsWhatIsInView` (`UseInView`). Severity: **medium** (the callback that must run once runs again, and `inView` goes back to false; needs an option change after the element was seen).*

`setRef` has the options in its dependency list (`useIntersectionObserverRef.ts:135-145`), so a changed `threshold`, `root`, `rootMargin`, `scrollMargin`, `trackVisibility`, `delay`, `fallbackInView`, `skip` or `triggerOnce` gives React a new ref callback. React calls the old one with `null` and the new one with the element. When `triggerOnce` has fired, `stopObserving` has set `observerState.node` to `null` (`:102-105`), so the new `setRef` takes the "different element" path (`:78`) and observes again, and the browser's first entry for a new observation is always delivered.

Counterexample, in React terms (React 19, no StrictMode; React 18 is the same):

1. `<Hook triggerOnce>` mounts and the element scrolls into view. The browser reports it; `onChange(true)` runs once, `inView` is true, and `stopObserving` unobserves.
2. The element scrolls out of view. Nobody observes it, so nothing happens and `inView` stays true, as `triggerOnce` promises.
3. The app changes an option, for example `threshold` from 0 to 0.5. The ref callback changes, and the new one observes the element again.
4. The browser delivers the first entry of the new observation. If the element is still in view, `onChange(true)` runs a second time. If it has scrolled out, `onChange(false)` runs and `inView` is false. The element had been seen and `triggerOnce` was on.

Turning `skip` on and off does the same (`skip` is a dependency; `:87-91` drops the observation and `:93-133` starts it again). The README says `skip` is for turning observation "on and off", and the open pull request #794 below calls the repeat after `skip` expected, so that path may be intended; an option that only tunes the observer (`threshold`, `rootMargin`, `root`) has no such reading.

Real React, `repro/react-intersection-observer.repro.test.mjs`: `useInView with triggerOnce calls back again after an option changes` and the same for `useOnInView`: `onChange` calls are `[true, true]`; `useInView with triggerOnce reports out of view after an option changes`: `inView` is `false` and the calls are `[true, false]`; `useInView with triggerOnce calls back again after skip goes true and false`. Each passes on React 18.3.1 and 19.3.1, StrictMode on and off. The `control:` tests (no option change) call back once.

```sh
cd examples/react-intersection-observer/repro && npm run install:all && npm test
```

Upstream: **not reported.** Related: [#781](https://github.com/thebuilder/react-intersection-observer/issues/781) / [#782](https://github.com/thebuilder/react-intersection-observer/pull/782) (closed, `<InView>` did not observe again when `triggerOnce` was turned off) and the open pull request [#794](https://github.com/thebuilder/react-intersection-observer/pull/794) (`<InView>` with a true `fallbackInView`: `onChange` called twice with `triggerOnce`), whose text calls the second call after `skip` is turned off again the behaviour of native observation. Neither covers an option change in the hooks. Model fix (`FixOnce`): a hook that stopped observing an element for `triggerOnce` does not observe that element again. Not applied to the project's code.

### 2. `<InView>` observes again at every render of the parent that writes a new threshold array

*Invariants `NoRepeatedOnChange`, `FiresOnce`, `ShowsWhatIsInView` (`InViewClass`). Severity: **medium** (`onChange` runs after every render of the parent with nothing changed, an observer is torn down and made at each render, and `triggerOnce` stops being once).*

`componentDidUpdate` compares the options of the previous and the next props with `!==` (`InView.tsx:87-102`). `threshold` may be an array, and `threshold={[0, 0.5, 1]}` written in the JSX is a new array each time the parent renders. The comparison is then true, so `componentDidUpdate` calls `unobserve()` and `observeNode()`. The hooks avoid this: they put `threshold.toString()` in the dependencies (`useIntersectionObserverRef.ts:136`).

Counterexample (React 19, no StrictMode): `<InView threshold={[0, 1]} onChange={...}>` mounts and the element is in view; `onChange(true)` runs. The parent renders again for any reason (a counter). `componentDidUpdate` finds a different array, unobserves, and observes the element; the browser delivers the first entry of the new observation: `onChange(true)` again, with the element in view before and after. With `triggerOnce`, `onChange(true)` runs once more, and after the element has scrolled out, the next parent render makes `inView` false.

Real React: `<InView threshold={[0, 1]}> calls onChange again, with nothing changed, each time the parent renders` (3 renders: calls `[true, true, true, true]`), `<InView triggerOnce threshold={[0, 1]}> leaves "once" when the parent renders` (`inView` false, calls `[true, false]`), and `control: <InView> with the same array object` (calls `[true]`). Passes on React 18.3.1 and 19.3.1, StrictMode on and off.

Upstream: **not reported in this form.** Related: closed [#251](https://github.com/thebuilder/react-intersection-observer/pull/251) (2019, "Add note about constant threshold array", fixes [#248](https://github.com/thebuilder/react-intersection-observer/issues/248)); the current README and docs have no such note. The open pull request [#788](https://github.com/thebuilder/react-intersection-observer/pull/788) adds `fallbackInView` to the same comparison in `componentDidUpdate`. Model fix (`FixCompare`): compare the contents of the array (as the hooks do). Not applied to the project's code.

### 3. A changed option replays the first entry to `onChange`

*Invariant `NoRepeatedOnChange` (`UseInView`, `InViewClass`). Severity: **low** (a callback that says "in view" or "out of view" again with the same value; no wrong state).*

`onChange` is documented as called "whenever the in view state changes" (`src/index.tsx:60` and `:88`, and the README's options table). The new observation that an option change starts always gets a first entry, and the hook gives it to `onChange` (`useInView.tsx:64-75`): the only filter is the very first false, and only while `lastInViewRef` is undefined.

Counterexample: the element is in view and `onChange(true)` has run; the app changes `threshold`; the new observer reports the element in view; `onChange(true)` runs again. Or, with `initialInView` not given, the element is out of view, the first false is ignored, the option changes, and the next false is not ignored: `onChange(false)` runs with nothing having changed.

Real React: `useInView calls onChange(true) again when an option changes while the element stays in view` (calls `[true, true]`), `useInView calls onChange(false) when an option changes while the element stays out of view` (`[]` then `[false]`), `control: useInView does not call onChange again when no option changes`. React 18.3.1 and 19.3.1, StrictMode on and off.

Upstream: **not reported.** The text of open [#794](https://github.com/thebuilder/react-intersection-observer/pull/794) treats the same replay after `skip` as the behaviour of native observation, so this may be intended; it is listed because the documented contract says otherwise. Model fix (`FixRepeat`): ignore an entry whose value is the one the hook already has, but still stop observing for `triggerOnce`. Not applied to the project's code.

### 4. A callback added to an element that is already observed is not told where it stands

*Invariant `ShowsWhatIsInView` (`UseInViewShared`). Severity: **low** (needs two subscribers to one element with the same options, the second added after the browser's first report; the hooks put one subscriber on each element, so it takes `observe()` itself or a ref shared by hand).*

`observe()` puts a second callback on the element's list and calls `observer.observe(element)` again (`observe.ts:151-157`). The browser does nothing for a target it already has, so the new callback gets no entry until the element's state changes.

Counterexample: a subscriber observes an element that is in view and hears `true`. A second subscriber with the same options observes the same element. It hears nothing. (A second subscriber added before the browser's first report is told, with the first.)

Real code and browser: `observe(): a callback added later to an element in view is not called` (the second callback has `[]` until the element scrolls out, then `[false]`; the control, added before the browser looked, hears `true`). The rule it relies on is checked in Chromium by `repro/io-semantics.chromium.mjs`: a second `observe()` gives no entry, `unobserve()` then `observe()` does. The test uses `harness.mjs`'s `IntersectionObserver`, which follows the specification. On React 18.3.1 and 19.3.1 (the test does not use React).

Upstream: **not reported.** The closed [#119](https://github.com/thebuilder/react-intersection-observer/issues/119) (2018) is about an older design with one instance for each element. Not modelled as a fix.

### 5. Under StrictMode, a report that comes before the effects replay makes `triggerOnce` fire twice

*Invariant `FiresOnce` (`UseInView` on React 19, `InViewClass` on React 18 and 19, StrictMode on, only scrolls). Severity: **low** (development only; needs the browser to report between the first commit and the replay of its effects).*

StrictMode runs the mount effects again (`componentWillUnmount` and `componentDidMount` of a class; on React 19 also the ref callbacks). If the browser has already reported the element in view and `triggerOnce` has stopped the observation, the replay starts it again: `InView.componentDidMount` calls `observeNode()`, and on React 19 the ref callback of the hooks is called with the element again, after `stopObserving` set `node` to `null`.

Counterexample: the first commit mounts `<InView triggerOnce>` (and some component with a `useEffect`, so that its passive effects are flushed in a later task). The element is in view and the browser reports before the passive effects flush: `onChange(true)` runs and the observation stops. The effects flush and StrictMode replays them: the element is observed again, and `onChange(true)` runs a second time.

Real React, `repro/timing.test.mjs` (no `act`, React's own scheduler): `<InView triggerOnce> under StrictMode calls onChange(true) twice` on 18.3.1 and 19.3.1; `useInView triggerOnce under StrictMode calls onChange(true) twice` on 19.3.1 and once on 18.3.1, which does not run ref callbacks again; the controls without StrictMode call once. This agrees with the model's table above. The window needs a passive effect in the first commit on React 18 (without one the class was called once in a check); on React 19 it was open with and without. The model has no such difference ([#82](https://github.com/soasme/React.tla/issues/82)).

Upstream: **not reported.** The closed [#650](https://github.com/thebuilder/react-intersection-observer/pull/650) added `componentDidMount` to `<InView>` for StrictMode remounts and is the reason the replay observes again. Model fix: `FixOnce` also removes it for the hook; the class has no model fix.

## Not modelled

- `fallbackInView` and a browser without `IntersectionObserver` (the open pull requests #788 and #794 are about it), `trackVisibility` and `delay`, the `root` element and `RootIds`, `scrollMargin`, thresholds as ratios (an entry is in view or not).
- `useOnInView`'s own filter on the first false (`useOnInView.tsx:52-56`); it shares the ref callback with `useInView`, which is what is modelled, and the tests run it for bug 1.
- Plain children of `<InView>` (`as`, no function children): `handleChange` does not call `setState` there.
- `useInView` as `{ ref }` merged with other refs, `<InView>`'s handling of `ref` through `handleNode` for a changing element, `initialInView` together with `fallbackInView`.
- React 17 (the synchronous fallback of `onIntersectionChangeRef`), server rendering, `<Activity>`.
- Entries: an entry's `intersectionRatio` and `isIntersecting` are one boolean, and the browser's rendering opportunities are a task that may run at any time.
- Timing: the report between commit and the replay of effects is any order, which the model allows also when real React 18 would not ([#82](https://github.com/soasme/React.tla/issues/82)); the model's counterexamples under StrictMode that do not hold without it are only claimed when `repro/timing.test.mjs` reproduces them (bug 5).
- With bug 1 fixed in the model, a "late subscriber" (bug 4) and bug 5 for the class are not fixed.

## Gaps in React.tla met while modelling

- [#79](https://github.com/soasme/React.tla/issues/79) a ref callback that returns a cleanup on some calls and nothing on others (React 19).
- [#80](https://github.com/soasme/React.tla/issues/80) the ref callback of a class instance reads the current `this.props`.
- [#81](https://github.com/soasme/React.tla/issues/81) props compared by identity (`prevProps.threshold !== this.props.threshold`); related to the open [#39](https://github.com/soasme/React.tla/issues/39).
- [#82](https://github.com/soasme/React.tla/issues/82) the StrictMode replay as a step that events and tasks can come before.
- Already open: [#40](https://github.com/soasme/React.tla/issues/40) (events delivered from the world to the instances that listen; here the browser's entries, kept in a queue of the world and delivered by tasks that do not say which entry they hold) and [#75](https://github.com/soasme/React.tla/issues/75) (order of tasks; here the entries of one observer arrive in order, which the model gets from a queue in the world).

## Rerun

```sh
# models: the bugs (exit 12) and the fixes (exit 0)
cd examples/react-intersection-observer
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInView.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInViewShared.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE InViewClass.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseInViewFixed.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE InViewClassFixed.tla
./check.sh UseInView        # one row for each invariant, React version and StrictMode setting

# real React 18.3.1 and 19.3.1 with react-intersection-observer 11.0.1
cd repro && npm run install:all && npm test
```

See [`examples/react-intersection-observer/README.md`](../../examples/react-intersection-observer/README.md) for the constants.

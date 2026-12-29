# usehooks-ts 3.1.1

**Project:** [juliencrn/usehooks-ts](https://github.com/juliencrn/usehooks-ts),
package `usehooks-ts` 3.1.1, tag `usehooks-ts@3.1.1`, commit
`61949134144d3690fe9f521260a16c779a6d3797`. Read-only clone; the models quote no
project code beyond one-line comments with the source line.
**Checked with:** Manyan 0.38.0 and TLC 1.8.0 (CI runs both), React.tla 0.2.0,
real React 18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 6 bugs, all reproduced in real React, in `useDebounceCallback` (3),
`useEventListener` (2) and `useLocalStorage` (1). `useInterval` and `useTimeout`:
no violation.

Everything is in [`examples/usehooks-ts/`](../../examples/usehooks-ts).

## What was modelled

Sources: `packages/usehooks-ts/src/` of the tag: `useDebounceCallback` (115 lines,
with `useUnmount`), `useEventListener` (121), `useLocalStorage` (191, with
`useEventCallback`), `useInterval` (43), `useTimeout` (44) and
`useIsomorphicLayoutEffect`, 570 lines in all.

| model | what it holds |
|---|---|
| `UseDebounceCallback.tla` | a component under a parent that can unmount it. The hook's three parts: `useUnmount` effect, `useMemo` of the lodash instance, the effect that sets `debouncedFunc.current`. Debounce timers are tasks, one per call, and a call cancels the timer of the earlier call of the same instance. A new `func` (an inline function) is a new instance. |
| `UseEventListener.tla` | `useEventListener('click', handler, ref)` with `<div ref={ref}>` shown and hidden up to three times; the effect reads `ref.current ?? window`; clicks on the `<div>` and elsewhere. |
| `UseLocalStorage.tla` | a component whose key changes, a store of two keys, an `[key]` effect that reads again, the `storage` and `local-storage` listeners (attached in passive effects), writes by the component and by another tab, and a consumer effect on `[key, value]`. |
| `UseIntervalTimeout.tla` | `useInterval` and `useTimeout` together: callback saved in a layout effect, timer set in a passive effect on `[delay]`, `null` delay, new callbacks, delay changes, unmount. |

**Not modelled:** JSON serializers and `initializeWithValue` of `useLocalStorage`;
`removeValue`; a storage that throws; server rendering; `leading`, `trailing`,
`maxWait` and `flush` of the debounce, and lodash's clock; the length of a delay
(a timer may fire in any order against the others, see
[#38](https://github.com/soasme/React.tla/issues/38)); a value written to storage
before the mount (see [#37](https://github.com/soasme/React.tla/issues/37)); the
options argument of `addEventListener`; events other than `click`; the other hooks of the package.
Gaps in React.tla: [#37](https://github.com/soasme/React.tla/issues/37),
[#38](https://github.com/soasme/React.tla/issues/38),
[#40](https://github.com/soasme/React.tla/issues/40),
[#41](https://github.com/soasme/React.tla/issues/41).

## Invariants

| invariant | in React terms |
|---|---|
| `AtMostOneWaiting` | a debounced function has at most one invocation waiting |
| `NoCallAfterUnmount` | once the component is gone, the debounced function does not run |
| `IsPendingIsAccurate` | when React is at rest, `isPending()` says whether the instance the component calls is waiting |
| `NeverHearsTheWindow` | a listener given an element ref is never run by a click outside that element |
| `FollowsTheElement` | at rest, a listener given an element ref is on the element that is on screen |
| `ShowsStoredValue` | at rest, `useLocalStorage` returns what storage holds for its key, also after writes by another tab |
| `NeverTorn` | an effect on `[key, value]` never sees a key with the value of another key |
| `NoTickAfterUnmount`, `NoAlarmAfterUnmount` | no timer runs the callback after unmount, StrictMode included |
| `OneTimerEach` | at most one interval and one timeout wait at a time |
| `IntervalFollowsDelay`, `TimeoutFollowsDelay` | a `null` delay stops the timer; another delay starts one |
| `CallsLatestCallback` | at rest, a timer calls the callback of the latest render |

Each invariant was shown able to fail: breaking one line of a model (dropping
a `clearInterval`, an effect dependency, the storage listener) makes it fail
with exit status 12.

## Bugs

Counterexamples are from Manyan; "steps" are what the user of the app, the
timers and React do, in order. The models fail the same way on React 18 and 19,
with StrictMode on and off, except where noted. Repro tests are in
`examples/usehooks-ts/repro/repro.test.mjs`; the output shown is from
`REPRO_DIR=react-19.3.1 node --test repro.test.mjs`, and React 18.3.1 gives the
same.

### 1. `useDebounceCallback`: `isPending()` is true whenever nothing is waiting · medium

*Invariant:* `IsPendingIsAccurate`. *Source:* `useDebounceCallback.ts`,
`wrappedFunc.isPending = () => !!debouncedFunc.current`.

Steps (3 states): the component mounts; its passive effects run, and the effect
that does `debouncedFunc.current = debounce(...)` sets the ref. Nothing was ever
called, and `isPending()` is `true`. The ref holds a second lodash instance
that nothing calls, so it is truthy for the life of the component, and after
the call has run `isPending()` is still `true`. Before the first effect it is
`false`.

Repro: the test calls `debounced()`, waits for it to run, and reads
`isPending()` before and after.

```
not ok 1 - useDebounceCallback: isPending() is false when nothing is waiting
  + actual - expected   { after: true, before: true }  vs  { after: false, before: false }
```

Severity: medium. The hook returns a wrong answer on every read; a spinner or a
guard built on it is always on. Not cosmetic, not a crash.

Upstream: reported. [#639](https://github.com/juliencrn/usehooks-ts/issues/639)
(issue, open), fixes in [#610](https://github.com/juliencrn/usehooks-ts/pull/610) and
[#501](https://github.com/juliencrn/usehooks-ts/pull/501) (open), also in the text of
[#628](https://github.com/juliencrn/usehooks-ts/pull/628) (closed).

Fix modelled: `isPending` asks the instance the component calls (`Fixed = TRUE`).
Not run in React.

### 2. `useDebounceCallback`: a pending call still runs after unmount · medium

*Invariant:* `NoCallAfterUnmount`. *Source:* `useDebounceCallback.ts`,
`useUnmount(() => debouncedFunc.current.cancel())`.

Steps (8 states): mount; effects run; the user calls `debounced(x)` and a timer
starts on the `useMemo` instance; the parent stops rendering the component; its
cleanup cancels `debouncedFunc.current`, which is the other instance; the timer
fires and `func` runs with the component gone (`afterUnmount = TRUE`).

Repro: call `debounced('x')`, unmount, wait. `ran` is `['x']`, expected `[]`.

```
not ok 2 - useDebounceCallback: a pending call does not run after unmount
  + actual - expected   + [ 'x' ]   - []
```

Severity: medium. A callback that closes over unmounted state runs: a leak and a
`setState` or request after the component left. The hook's own cancel on unmount
does nothing.

Upstream: reported as a defect in the text of
[#628](https://github.com/juliencrn/usehooks-ts/pull/628) (closed, not merged), with
open fix PRs [#720](https://github.com/juliencrn/usehooks-ts/pull/720) and
[#747](https://github.com/juliencrn/usehooks-ts/pull/747), and
[#686](https://github.com/juliencrn/usehooks-ts/pull/686) (flush on unmount). No
open issue found for it.

Fix modelled: one instance for the life of the component, cancelled on unmount
(`Fixed = TRUE`). Not run in React.

### 3. `useDebounceCallback`: an inline `func` defeats the debounce · medium

*Invariant:* `AtMostOneWaiting`. *Source:* `useDebounceCallback.ts`,
`useMemo(() => debounce(func, delay, options), [func, delay, options])`.

Steps (8 states): the user calls `debounced(a)` and a timer starts; the component
renders with a new inline `func`, so `useMemo` makes a new instance; the user
calls `debounced(b)`; the new instance starts its own timer. Two timers wait; both
fire.

Repro: `ran` is `['a', 'b']`, expected `['b']`.

```
not ok 3 - useDebounceCallback: calls before and after a re-render with a new func are one call
  + actual - expected   [ + 'a', 'b' ]
```

Severity: medium. The one thing the hook is for does not happen when `func` is
not stable (an inline arrow, the usual case; the docs' example passes a `setState`,
which is stable).

Upstream: reported. [#656](https://github.com/juliencrn/usehooks-ts/issues/656) (open),
[#634](https://github.com/juliencrn/usehooks-ts/issues/634) (closed as completed),
[#501](https://github.com/juliencrn/usehooks-ts/pull/501) (open PR), and for an
unstable `options` object [#703](https://github.com/juliencrn/usehooks-ts/issues/703)
and [#726](https://github.com/juliencrn/usehooks-ts/pull/726).

Fix modelled: one instance for the life of the component, the latest `func`
read through a ref. Not run in React.

### 4. `useEventListener(name, handler, ref)`: listens to the window when the element is not there yet · medium

*Invariant:* `NeverHearsTheWindow` (and `FollowsTheElement`). *Source:*
`useEventListener.ts`, `const targetElement = element?.current ?? window`, in an
effect with `[eventName, element, options]`.

Steps: the component mounts with the `<div ref={ref}>` hidden; the effect finds
`ref.current` null and adds the listener to the window; the user shows the
`<div>`, and the effect does not run again, because the ref object has not changed;
the user clicks outside the `<div>` and the handler runs.

Repro: `<Panel>` with `useEventListener('click', onClick, ref)` and a button that shows
the `<div ref={ref}>`. After showing it, a click on `document.body` calls `onClick`.

```
not ok 4 - useEventListener: with a ref, a click outside the element is not heard
  + actual - expected   + [ 'BODY' ]   - []
```

Severity: medium. The handler runs for events it was never meant to get
(click-outside logic runs on every click), silently.

Upstream: reported in 2022 as the text of
[#140](https://github.com/juliencrn/usehooks-ts/pull/140) ("hooks to window when
ref.current is null", closed 2022-04-29, not merged). The code of 3.1.1 still has
`?? window`. No open issue found.

Fix modelled: do not fall back to the window when a ref was given, and run the
effect again when the element changes (`Fixed = TRUE`). Not run in React.

### 5. `useEventListener(name, handler, ref)`: the listener stays on a replaced element · medium

*Invariant:* `FollowsTheElement`, with `StartOpen = TRUE` (so bug 4 does not
apply). *Source:* the same effect.

Steps: the component mounts with the `<div>` shown and the listener is added to it;
the user hides the `<div>` and shows it again, which is a new DOM element and the
same ref object; the effect does not run again; the listener is on the old,
detached element.

Repro: `<Panel initialOpen>`; hide, show, click the new `<div>`. `heard` is `[]`,
expected `['panel']`.

```
not ok 5 - useEventListener: the listener follows a new element
  + actual - expected   + []   - [ 'panel' ]
```

Severity: medium. Events on the new element are lost, with no error.

Upstream: not reported (searched for the ref, element and conditional rendering;
only #140 above touches the ref).

### 6. `useLocalStorage`: the render after a key change returns the old key's value · low

*Invariant:* `NeverTorn` (`ShowsStoredValue` holds). *Source:* `useLocalStorage.ts`,
`useEffect(() => { setStoredValue(readValue()) }, [key])`.

Steps: the component renders with key `a`; its `key` changes to `b`; React renders and
commits with `key = b` and the value read for `a`; the passive effects run: the
consumer's `useEffect` on `[key, value]` sees `(b, value of a)`, and the hook's own
effect sets the value of `b`, which renders again.

Repro: two keys with values in storage; render with `a`, then `b`. The returned
values and the consumer's effects include `['b', 'value of a']`.

```
not ok 6 - useLocalStorage: an effect on [key, value] never sees the value of the previous key
  effects: [ [ 'b', 'value of a' ] ]   renders: [ [ 'b', 'value of a' ] ]
```

Severity: low. One committed frame shows the old value, and a consumer effect on
`[key, value]` (a save, a request) runs with the wrong pair. The window is one
render, and it heals.

Upstream: not reported. [#296](https://github.com/juliencrn/usehooks-ts/issues/296)
(closed) asked for the value to change with the key, which the `[key]` effect
added; the frame before it runs is the one here.

Fix: not modelled (no `Fixed` in this model). Derive the state while rendering
when the key changes, or read from storage with `useSyncExternalStore`.

## No bug found

`useInterval` and `useTimeout`, with a callback and delays that change, a `null`
delay and unmount, StrictMode on and off, on React 18 and 19: all six invariants of
`UseIntervalTimeout.tla` hold, and so do the three control tests in real React.
`useLocalStorage` keeps `ShowsStoredValue` (the value at rest is storage's) under
writes by the component and by another tab, in the model's bounds.

Bounds: two mounts, two storage writes by another tab, two writes by the component,
one key change; three debounce calls and three `func` versions; three shows of
the `<div>`; two callback versions, two delay changes. A bounded pass means no
violation within those bounds.

## Model mistakes met on the way

* The first debounce model counted "not yet set up" as unmounted, and reported a call after
  unmount that is only one before the passive effects ran. Fixed with a flag that the
  effect has run once.
* The first event-listener model gave each StrictMode re-attach of the ref callback a
  new element number, so the fixed hook failed under React 19 with StrictMode. The
  number is now that of the show, and a re-attach keeps it, as the DOM node is the same.
* A fix for `useLocalStorage` that read the store at the click (rather than in
  render) failed under React 19 because of an older effect's write, so no fix is claimed.

## Rerun

```sh
node tests/models.mjs                                    # from the repo root: all models, as CI does
cd examples/usehooks-ts
./run.sh UseDebounceCallback                             # each invariant, React 18/19, StrictMode on/off
./run.sh UseDebounceCallback Fixed=TRUE                  # with the fix: all hold
./run.sh UseEventListener Fixed=FALSE StartOpen=TRUE     # bug 5 alone
./run.sh UseLocalStorage
./run.sh UseIntervalTimeout
cd repro && npm run install:all && npm test              # real React 18.3.1 and 19.3.1
```

Results of `run.sh` for the code as written, on all four combinations of React
18 or 19 and StrictMode on or off: `UseDebounceCallback` violates its 3 invariants;
`UseEventListener` violates both (with `StartOpen=TRUE`, only `FollowsTheElement`);
`UseLocalStorage` violates `NeverTorn` and keeps `ShowsStoredValue`;
`UseIntervalTimeout` keeps all six. With `Fixed=TRUE`, the two hooks that have a fix keep all of
theirs.

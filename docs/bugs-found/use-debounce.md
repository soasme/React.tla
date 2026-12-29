# use-debounce 10.1.3

[use-debounce](https://github.com/xnimorz/use-debounce) 10.1.3, commit
`030d7e1a3a3b24c830c6f0be77d48ff2f4a18183` (the `10.1.3` commit, the npm `latest`;
the repository's newest git tag is `10.0.6`, so the pin is the release, not a tag).
Model, repro and commands: [examples/use-debounce](../../examples/use-debounce/README.md).
Checked with Manyan 0.38.0 and React.tla 0.2.0, against React 18.3.1 and 19.3.1.

Result: **2 bugs, both reproduced on the published package in real React.**

## What was modelled

`src/useDebouncedCallback.ts` (380 lines), which `useThrottledCallback`
(`maxWait: wait`) and `useDebounce` call:

* the hook's refs (`timerId`, `lastCallTime`, `lastInvokeTime`, `lastArgs`, `mounted`) and the
  functions `debounced()`, `timerExpired`, `trailingEdge`, `shouldInvoke`, `flush`, `cancel`;
* the options `leading`, `trailing`, `maxWait`, `flushOnExit`, as constants of the model;
* the mount effect (`mounted = true`, cleanup with `flushOnExit` flush);
* time as a number in the world; each `setTimeout` is a React.tla `Task` that cannot finish before
  it is due;
* a parent that mounts and unmounts the component, a mount-time call (an autosave effect), a
  click that calls the debounced function, `flush()` and `cancel()`;
* React 18 and 19, StrictMode on and off, leading/trailing/maxWait sets including the
  throttle's `maxWait = wait`;
* the hide and show of React 19's `<Activity>`, written by hand in `UseDebounceActivity.tla`, since React.tla
  did not model `<Activity>` then ([#32](https://github.com/soasme/React.tla/issues/32)).

## Invariants

1. `NoFlushWhileMounted`: the callback is not run by `flushOnExit` unless the component is being
   removed (the parent's button has closed it). StrictMode's replay is not an exit.
2. `NothingStuck`: when no timer is in flight and the component is mounted, `isPending()` is false and no call
   waits. In the Activity model: while shown, `timerId` is set only if a timer is running, and a waiting call
   has a timer.

Both fail on an edited model (a mutation that stops `trailingEdge` from clearing `lastArgs`
violates `NothingStuck`). The runs that pass: React 18 and 19, StrictMode on and off, with and without the mount-time call,
`flushOnExit` on and off, `leading`, `trailing: false`, `maxWait` of 3 with `wait` 2 and the throttle's `maxWait = wait`. Bounds: two
mounts, three tasks, time up to 4 (6 in one larger run), one or two clicks, one flush or cancel.

## Bugs

### 1. `flushOnExit` runs the callback right after mount under StrictMode (low)

```js
const save = useDebouncedCallback(persist, 100, { flushOnExit: true });
useEffect(() => { save('m'); }, []);   // autosave on mount
```

Counterexample (UseDebounce.tla, React 18 and 19, StrictMode, `flushOnExit`, `MountCall`; 5 states):
the Host mounts; the hook's effect sets `mounted = true`; the component's own effect calls `save('m')`, which
starts a timer; StrictMode replays the effects, so the hook's cleanup runs, sees `flushOnExitRef.current`,
and calls `flush()`: `persist('m')` runs at once, before the wait and with the component mounted. The replayed
effect calls `save('m')` again, and `persist('m')` runs a second time after the wait. In production there
is one call after the wait. With StrictMode off the invariant holds.

Real React (`repro/use-debounce.test.mjs`, `REACT=18` and `REACT=19`):

```
✖ flushOnExit does not run the callback while mounted (StrictMode true, React 19)
  AssertionError: persist() ran before the wait, with the component still mounted
  + actual - expected
  + [ 'm' ]  - []
✖ in StrictMode the call runs twice for one save (React 19)
  + actual - expected   [ 'm', + 'm' ]
✔ flushOnExit does not run the callback while mounted (StrictMode false, React 19)
✔ flushOnExit runs the pending callback on a real unmount (React 19)
```

React 18.3.1 gives the same two failures and two passes. Severity: **low**. Development only, but the callback
is the one `flushOnExit` is for (saves, requests), so a development build sends each autosave twice. A fix
is not obvious: the cleanup cannot tell a StrictMode replay (or an `<Activity>` hide) from an unmount.
Upstream: **not reported** (searched `flushOnExit`, `StrictMode`, `unmount` in issues and PRs; flushOnExit
came with PR #204 and #231 and issue #205, none of them mention StrictMode).

### 2. A timer that fires while `<Activity>` is hidden leaves the debounced function dead (medium)

```js
<Activity mode={mode}><Search /></Activity>   // Search: useDebounce(text, 500)
```

Counterexample (UseDebounceActivity.tla, React 19, StrictMode on or off): the user calls the debounced function, a
timer starts; the Activity hides, which runs the hook's cleanup (`mounted = false`); the timer fires and
`timerExpired` returns at `if (!mounted.current) return;` without clearing `timerId`; the Activity shows, and
`mounted = true` again. `timerId.current` still holds the fired timer, so `isPending()` is true, and every later
call finds a "running" timer in `debounced()` (`if (!timerId.current) startTimer(...)`) and starts none: it never runs.
The refs live as long as the component, so nothing resets it.

Real React 19.3.1:

```
✖ after Activity hides and shows a component, the debounced function still works (React 19)
  AssertionError: isPending() is true with no timer running
✖ after Activity hides and shows a component, useDebounce follows its value (React 19)
  AssertionError: the debounced value never caught up   'a' !== 'c'
```

React 18 has no public `<Activity>`, and without it nothing cleans an effect up and sets it up again
with real time in between (StrictMode's replay is synchronous), so the two tests are skipped there.
Severity: **medium**: a stuck debounce, and with `useDebounce` a value that stays stale for good (the
pending call is also dropped). The trigger is narrow: hide an Activity for longer than `wait` with a call pending.
Fix (checked in the model, `Fixed = TRUE`, no violation; not run against the real code): in `timerExpired`, clear
`timerId` and `lastArgs` when returning for `!mounted`. Upstream: **open PR
[#242](https://github.com/xnimorz/use-debounce/pull/242)** "fix: resume a debounced call that expired while hidden by
Activity" describes this bug and is not in 10.1.3; no issue.

## Model mistakes fixed on the way

* Bounds written in `Render` (`w.typed < MaxTyped`) did not stop a handler, which stays on screen until React renders
  again; the search never finished. The handlers now check their own bound.
* `[r EXCEPT !.a = @.b]` reads `@` as the old `a`, not the record; an early crash, fixed.

No violation was dismissed as a model mistake after a failed repro.

## Not modelled

* `useDebounce`'s call of `debounced(value)` **during render** (the model needs `Render` to write refs: [#46](https://github.com/soasme/React.tla/issues/46)).
  Its other half, the timer and forceUpdate, is the same code as the callback's. It is tested in real React
  only for the Activity case above.
* A change of options between renders (`wait`, `trailing`, `flushOnExit`): the memoized `debounced`
  is rebuilt but a pending timer keeps the old closure and its options. Not checked, so possible bugs in this are unknown.
* `visibilitychange` and the page's close, `requestAnimationFrame` when `wait` is omitted, `debounceOnServer`, the
  return value of the callback (`result`), `this` and `forceUpdate`/`isPending` re-renders.
* The clock is a small integer and `Date.now()` never goes backwards; timers cannot fire early or in a coarse clock.
* The Activity model is a hand-written abstraction (the refs and the timer in the world, hide and show as steps of
  the world). React.tla does not check it against React; the real-React test does.

## Gaps in React.tla

* `<Activity>`: [#32](https://github.com/soasme/React.tla/issues/32) (existing; modelled since).
* Timers and a clock: [#38](https://github.com/soasme/React.tla/issues/38) (existing); here a `Task` that re-arms itself until due.
* Render-phase side effects and refs written in `Render`: [#46](https://github.com/soasme/React.tla/issues/46) (new).
* `Env` results cannot start tasks or write refs: [#47](https://github.com/soasme/React.tla/issues/47) (new).

## Rerun

```sh
cd examples/use-debounce && ./check.sh
cd repro && for v in 18 19; do npm ci --prefix react-$v; done
REACT=18 node --test --test-force-exit use-debounce.test.mjs
REACT=19 node --test --test-force-exit use-debounce.test.mjs
```

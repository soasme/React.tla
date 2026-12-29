# react-idle-timer 5.7.3

[react-idle-timer](https://github.com/SupremeTechnopriest/react-idle-timer) 5.7.3, commit
`51bd8cbed842b151dfbbeb96af047ac5a6fc9b7b` (the `📦️ 5.7.3` commit on `master`, the npm `latest`;
the repository's newest git tag is `5.7.2`, so the pin is the release, not a tag).
Model, repro and commands: [examples/react-idle-timer](../../examples/react-idle-timer/README.md).
Checked with Manyan 0.38.0 and 0.38.1 (and TLC 1.8.0, as CI does) and React.tla 0.2.0, against React 18.3.1 and 19.3.1.

Result: **9 bugs, all reproduced on the published package in real React 18.3.1 and 19.3.1, StrictMode on and off.**

## What was modelled

`src/useIdleTimer.tsx` (954 lines) and, for `crossTab`, `src/TabManager/index.ts` (226 lines):

* the hook's refs (`idle`, `prompted`, `paused`, `firstLoad`, `eventsBound`, `tId`, `lastActive`, `lastIdle`,
  `idleTime`, `totalIdleTime`, `remaining`, `timeoutRef`, `promptTimeoutRef`) and the functions `start`,
  `reset`, `activate`, `pause`, `resume`, `getRemainingTime`, `createTimeout`, `destroyTimeout`,
  `togglePrompted`, `toggleIdle`, `toggleActive`, `toggleIdleState`, `eventHandler`, `bindEvents`,
  `unbindEvents`, with `promptBeforeIdle` and `stopOnIdle` as constants of the model;
* its effects in the order of the source (options, `disabled`, handler, mount, dynamic start, dynamic
  events, `firstLoad`), so that StrictMode's replay and a changed `timeout` run them as React does;
  the cleanup of the mount effect (`callOnAction.cancel()`, `destroyTimeout()`, `unbindEvents(true)`);
* the debounced `onAction` (`debounce`): a pending timer for each debounced function, told apart by
  the `debounce` value that made it, and the closure the mount effect captured;
* time as a number in the world; each `setTimeout` is a React.tla `Task` that cannot finish before it is due;
* a parent that changes `timeout` and `debounce` and unmounts the component; buttons that call
  `pause()`, `resume()`, `reset()`, `activate()`; a user's activity on the document, which does nothing
  when the hook has no listeners bound; callbacks that set the component's state (`onPrompt`, `onIdle`,
  `onActive`) and are logged with whether the component was mounted;
* `crossTab` (`CrossTab.tla`): two tabs, each an instance with its own `TabManager` (registry, `allIdle`),
  `REGISTER`, `DEREGISTER`, `START`, `IDLE`, `ACTIVE` messages as per-channel FIFO queues delivered by
  tasks (the async world event), the timers, `syncTimers` on or off, the second tab present from the
  start or opened later;
* React 18 and 19, StrictMode on and off.

## Invariants

1. `NoCallbackAfterUnmount`: no callback reaches the app after the component unmounted.
2. `PausedStaysPaused`: after `pause()`, until `resume()`, `start()`, `reset()` or `activate()`, the hook is paused;
   a prop change does not end it.
3. `TimerWithinPhase`: the next expiry is at most one phase away (`timeoutRef` when quiet, `promptTimeoutRef` when prompted).
4. `IdleCanWake`: when idle and not stopped on idle, the document listeners are bound, so activity is heard.
5. `IdleTimeSane`: the total idle time is at most the time since mount.
6. `NotPromptedWhenIdle`: the hook is not prompted while idle.
7. `UiMatchesHook`: at rest, what the callbacks told the app (`prompt`, `idle`, `active`) is what the hook is,
   until the app calls `reset()` itself (`reset()` and `start()` do not call back, by design: the docs say so).
8. `NoIdleWhileOtherActive` (`CrossTab.tla`): a tab does not call `onIdle` while the user was active in another tab
   within `timeout` (not in the same tick).

Each fails on the unfixed model, holds on the fixed one (`Fixed = TRUE`), and `check.sh` shows the checks can fail
(`NeverIdle` is reachable). Bounds: `timeout` 4 (6 after the change), `promptBeforeIdle` 2, time up to 7 to 9,
two to three operations (`IdleTimer.tla`); `timeout` 2, time up to 4, one activity, two tabs, at most 10 tasks
(`CrossTab.tla`). Runs that pass: all invariants with all fixes, StrictMode on, `stopOnIdle` on and off,
`reset`, `activate`, a changed `debounce` and an unmount (`IdleTimerFixed*.tla`, 80 to 120 thousand states,
under Manyan and TLC), and `CrossTab` with `syncTimers` (the package's own way out).

## Bugs

Each model run is `./check.sh` in the example directory; each repro is
`REACT=18|19 node --test --test-force-exit --test-reporter=spec react-idle-timer.test.mjs` in `repro/`.
Real-React lines below are from React 19.3.1, StrictMode off; React 18.3.1 and StrictMode on fail the same way.

### 1. `pause()` then `resume()` before the prompt shows the prompt, and idle, `promptBeforeIdle` late (medium)

```js
useIdleTimer({ timeout: 10_000, promptBeforeIdle: 4_000 });   // prompt at 6 s, idle at 10 s
// at 1 s: idleTimer.pause(); idleTimer.resume();
```

Counterexample (`IdleTimer.tla`, `TimerWithinPhase`, 5 states of the model): the timer runs from `timeoutRef` (6 s)
to the prompt. `pause()` stores `remaining = getRemainingTime()`, the time to *idle* (9 s, `promptTimeout + timeout` less 1 s).
`resume()` runs `createTimeout(remaining)`, a 9 s timer that is a prompt timer, since `prompted` is false:
at 10 s the prompt shows (`togglePrompted`), and a full prompt timeout (4 s) later, at 14 s, the user is idle.
The prompt is 4 s late, idle 4 s late, for any pause, however short.

```
✖ pause and resume before the prompt keep the prompt and idle times (StrictMode false, React 19)
  AssertionError: the prompt is late
  + actual - expected   + []   - [ 'prompt' ]       (at 6 s the prompt should have shown)
```

Severity: **medium**: a session timeout that fires up to `promptBeforeIdle` late after any `pause()`
(for instance a pause while a modal or a long request is open). Suggested fix: in `pause()` (or `resume()`),
when not prompted, keep the time to the prompt: `remaining - promptTimeoutRef.current`. In the model: `Fixed`.
Upstream: **not reported** (searched `pause`, `resume`, `paused`, `promptBeforeIdle`; related: #265 asks
for `pause()` and `resume()` on visibility change).

### 2. `pause()` then `resume()` while the prompt is open: after idle, activity cannot wake the timer (medium)

```js
// timeout 10 s, promptBeforeIdle 4 s, stopOnIdle false
// the prompt is open (6 s): idleTimer.pause(); idleTimer.resume();
// idle at 10 s. A mousemove should call onActive.
```

Counterexample (`IdleCanWake`, 11 states): `pause()` unbinds the events. `resume()` binds them only
`if (!prompted.current)`, and the prompt is open, so they stay unbound. The prompt timer ends in
`toggleIdle()`, which with `stopOnIdle` false does not bind them either. The hook is idle with no listener:
the user's activity is never heard; only `activate()` ends it.

```
✖ activity after a pause/resume in the prompt still ends idle (StrictMode false, React 19)
  AssertionError: idle, and a mousemove does not wake it
  actual: [ 'prompt', 'idle' ]   expected: [ 'prompt', 'idle', 'action', 'active' ]
```

Severity: **medium** (stuck: the app stays "idle", for instance on a "session expired, move to continue" screen, until the
app calls `activate()`). Suggested fix: bind the events in `toggleIdle()` when `!stopOnIdle`. In the model: `Fixed`.
Upstream: **not reported** (related, other flows: open #346, closed #214 "Activity not being detected when onPrompt is called").

### 3. A changed `timeout` ends `pause()` (medium)

```js
const { pause } = useIdleTimer({ timeout });   // pause() called, then the parent re-renders with another timeout
```

Counterexample (`PausedStaysPaused`, 7 states): the options effect, after `firstLoad`, calls `start()`.
`start()` sets `paused = false`, binds the events and starts a timer. A paused timer runs again, and
the user is idle `timeout` later although the app paused it. The same code runs for a changed `promptBeforeIdle`, and the `Dynamic events` effect calls `start()` for a changed `element` or
`events` (read in the source; only `timeout` is replayed in real React).

```
✖ a changed option does not resume a paused timer (StrictMode false, React 19)
  AssertionError: the timer ran while paused and went idle
  + actual - expected   + [ 'idle' ]   - []
```

Severity: **medium** (lost update: the pause is dropped, onIdle fires during the pause, for instance a timeout read from
config that arrives after the first render). Suggested fix: `if (paused.current) return` in the options effect after
the refs are set. In the model: `Fixed`. Upstream: **not reported** (related: open #407, a config option that changes
after the first render, for `crossTab`).

### 4. A changed option while the prompt is open ends the prompt without `onActive` (medium)

Counterexample (`UiMatchesHook`, 9 states): the app opens its dialog in `onPrompt`. The options effect
re-runs (`timeout` changes), and calls `onActive` only `if (idle.current)`, then `start()`, which sets `prompted = false`
and restarts the timer. `isPrompted()` is false, the app's dialog (set by `onPrompt`, closed by `onActive`) stays open.

```
✖ a changed option while prompted tells the app (StrictMode false, React 19)
  AssertionError: the app was never told: its prompt dialog stays open
  actual: [ 'prompt' ]   expected: [ 'prompt', 'active' ]
```

Severity: **medium** (stuck UI: the "are you still there?" dialog stays up with a hook that is not prompted,
and the countdown that the dialog shows ends in nothing). Suggested fix: emit `onActive` when `idle.current || prompted.current`.
In the model: `Fixed`. Upstream: **not reported** in this form (related, the idle case, closed: #143 "onActive not called if timeout changes").

### 5. `reset()` or `activate()` before the first idle adds the time since the epoch to the idle time (high)

```js
idleTimer.reset();               // any time before the first idle
idleTimer.getTotalIdleTime();    // about Date.now(), 1.7e12 ms
```

Counterexample (`IdleTimeSane`, 4 states): `lastIdle` starts as `null`. `reset()` and `toggleActive()` do
`totalIdleTime.current += now() - lastIdle.current`, and `now() - null` is `now()`. `activate()` from a prompt
goes through `toggleActive()`, so `getIdleTime()` and `getTotalIdleTime()` are `Date.now()` too.
`getActiveTime()` and `getTotalActiveTime()` clamp their negative result to 0.

```
✖ reset before the first idle does not add idle time (StrictMode false, React 19)
  AssertionError: getTotalIdleTime() = 1001000        (the mock clock started at 1000000 ms)
✖ activate from the prompt does not add idle time (StrictMode false, React 19)
  AssertionError: getIdleTime() = 1006000
```

Severity: **high** by the rule (wrong data returned: the idle time is about 55 years); it affects only the time getters, the
timers and callbacks are right. Suggested fix: add the idle time only when `lastIdle.current` is set. In the model: `Fixed`.
Upstream: **related, closed**: #195 and #257 (negative `getTotalActiveTime()` after `reset()`, the same ref); not reported
in this form (the idle getters, and `activate()`).

### 6. A debounced `onAction` runs after unmount when `debounce` changed (medium)

```js
useIdleTimer({ timeout, debounce });   // debounce 1000, then 2000; activity; unmount
```

Counterexample (`NoCallbackAfterUnmount`, `IdleTimer.tla`, 12 states, StrictMode on or off): `callOnAction` is a `useMemo` over
`[throttle, debounce]`: a new debounced function for each `debounce`, each with its own timer. The mount effect (`[]`)
captured the first one, and its cleanup calls `callOnAction.cancel()`: the first one's. The activity ran the second
one, whose timer is not cancelled. After the unmount it calls `onAction` of a component that is gone.

```
✖ onAction does not run after unmount when debounce changed (StrictMode false, React 19)
  AssertionError: onAction ran after unmount     + actual - expected   + [ 'action' ]   - []
✔ control: unmount ends the timers and the listeners (StrictMode false, React 19)       (debounce unchanged)
```

Severity: **medium** (leak: a timer outlives the component and calls user code; the same for `throttle`, which has no timer, only for
`debounce`). Suggested fix: keep the debounced function in a ref and cancel `ref.current` in the cleanup. In the model: `Fixed`.
Upstream: **not reported** (related, closed: #255 "Throttled/Debounced `onAction` functions are not cancelled on idle").

### 7. With `stopOnIdle` and a prompt, `isPrompted()` stays true once idle (low)

Counterexample (`NotPromptedWhenIdle`, 9 states): `toggleIdle()` resets `prompted` and `promptTime` only in the `else`
branch of `if (stopOnIdleRef.current)`. With `stopOnIdle` the hook is idle and still prompted: `isPrompted()` and
`isIdle()` are both true.

```
✖ not prompted once idle (StrictMode false, React 19)
  AssertionError: isPrompted() is true while idle
```

Severity: **low** (an app that reads `isPrompted()` after `onIdle` sees a stale flag; the callbacks are right).
Suggested fix: reset `prompted` in both branches. In the model: `Fixed`. Upstream: **not reported** (related, open: #396, #346 on `isPrompted`).

### 8. `pause()` with the idle timer overdue, then `resume()`, restarts a whole `timeout` (low)

Counterexample (`TimerWithinPhase` with only the fix of bug 1, `FixPhase = TRUE`; 11 states): the prompt is open and the idle timer is
due but has not run (a throttled background tab, a busy main thread). `getRemainingTime()` is 0, so
`pause()` stores `remaining = 0`, and `resume()` calls `createTimeout(0)`, which is `time || timeoutRef.current`: a whole `timeout`,
not the prompt's remainder, so the user who should be idle waits for another `timeout`.

```
✖ pause and resume with the idle timer overdue go idle at once (StrictMode false, React 19)
  AssertionError: idle, due 100 ms ago, waits another whole timeout    actual: [ 'prompt' ]
```

Severity: **low** (narrow window). Suggested fix: `createTimeout(remaining.current || 1)`, or do not use `||`. In the model: `Fixed`.
Upstream: **not reported**.

### 9. `crossTab` without `syncTimers`: a tab calls `onIdle` while the user is active in another tab (medium)

```js
useIdleTimer({ timeout, crossTab: true });     // in two tabs; syncTimers is 0 by default
```

Counterexample (`CrossTab.tla`, `NoIdleWhileOtherActive`, 12 states; also with both tabs present from the start): `new TabManager`
registers only itself, and sends `REGISTER` (receivers set the sender to `IDLE`, then `START` sets it to `ACTIVE`),
but nobody answers. A tab that opens after tab A has a registry of one entry. Activity in A is not sent to anyone without
`syncTimers` (`eventHandler` only calls `createTimeout()`), so when B's timer runs out, `manager.idle()` sees
`[B: IDLE]`, all idle, and B calls `onIdle` while the user works in A. The same ends with A: when A's timer ran out
while B was active, every registry says `A: IDLE`; A's `idle.current` stays false, so its next activity is not sent
(`manager.active()` is only called from `toggleIdleState` when idle), and B, later, finds all idle.
Messages are in the model as FIFO queues delivered by tasks; the checker delays them against timers, not past a tick.

```
✖ a tab opened later is not idle while another tab is active (StrictMode false, React 19)
  AssertionError: tab B said idle while the user was active in tab A     + [ 'idle' ]   - []
✖ a tab is not idle while the user is back in a tab that was idle before (StrictMode false, React 19)
  AssertionError: tab B said idle while the user was active in tab A
✔ with syncTimers no tab is idle while another is active (StrictMode false, React 19)
```

Severity: **medium** (for the app that logs out in `onIdle`: the user is logged out while working in another tab,
with the default `syncTimers`). The documented `syncTimers` avoids it (checked in the model and in real React).
Suggested fix: answer `REGISTER` with the tab's state, and send `ACTIVE` when activity comes in while the registry says
this tab is `IDLE`; or make `syncTimers` on by default for `crossTab`. In the model: `Fixed`.
Upstream: **not reported in this form**; related, open: #351 (a new tab opened while another is prompted), #155, #289.

## Not modelled

* `disabled` (its effect is there; the prop does not change), `startManually`, `timers`/worker timers, `immediateEvents`,
  `eventsThrottle` (0 in the repro; throttling drops events by design), `throttle` of `onAction`, `onPresenceChange`,
  `onMessage`, `message()`, `isLeader`, `leaderElection` and `LeaderElector`, `setOn*`, `withIdleTimer` and the context;
  the time getters other than the idle times.
* The prompt in `CrossTab.tla` (one tab's `prompt()` and the registry's `PROMPTED`), `pause()` and `resume()` across tabs.
* `eventHandler`'s `stopOnIdle` (a closure that reads the prop of the render of the last `handleEvent` effect) is the constant of
  the model, so a changed `stopOnIdle` is not checked. `toggleIdleState`'s call of `callOnAction.cancel()` (it cancels the closure's
  debounced function) is left out.
* The identity of the document listeners: the model has one flag. Listeners removed with another handler than the one added would not show.
* Native `BroadcastChannel` (the repro uses the package's `Polyfill`, since jsdom has none), the `storage` events of other windows,
  and a message that is slow compared to a timer: here a message arrives before the clock moves.
* Handlers and document events run only once the passive effects of the last commit have run ([#83](https://github.com/soasme/React.tla/issues/83)).

## Gaps in React.tla found

* [#115](https://github.com/soasme/React.tla/issues/115): a channel between instances (BroadcastChannel): messages delivered later, in order, to another instance.
* [#116](https://github.com/soasme/React.tla/issues/116): first-class time: timers that wait until they are due, and a clock.
* Already open and hit again: [#83](https://github.com/soasme/React.tla/issues/83) (an event between a commit and its passive effects),
  [#85](https://github.com/soasme/React.tla/issues/85) (cancel a task another instance started), [#102](https://github.com/soasme/React.tla/issues/102)
  (an `Env` result that starts tasks), [#91](https://github.com/soasme/React.tla/issues/91) (offer an event when the world says so: a document listener).

## Rerun

```sh
cd examples/react-idle-timer
./check.sh                                                              # the models, 18 and 19, StrictMode on and off
manyan -DTLA-Library=../../modules -noGenerateSpecTE IdleTimer.tla      # counterexample
cd repro && for v in 18 19; do npm ci --prefix react-$v; done
REACT=19 node --test --test-force-exit --test-reporter=spec react-idle-timer.test.mjs   # 22 fail (the bugs), 8 pass; also REACT=18
```

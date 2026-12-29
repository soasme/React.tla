# notistack 3.0.2

**Project:** [iamhosseindhv/notistack](https://github.com/iamhosseindhv/notistack), package
`notistack` 3.0.2 (the latest release), tag `v3.0.2`, commit
`39724d1a724e3f2f09eb84797f43402a19080529`. Read-only clone; the model quotes no project
code beyond one-line comments with the source line.
**Checked with:** Manyan 0.38.1 (CI runs 0.38.0) and TLC 1.8.0, React.tla 0.2.0, real React
18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 8 bugs (1 high, 3 medium, 4 low), all reproduced in real React on the published
`notistack@3.0.2`, in 13 repro tests: reusing a key loses a notification (1, 2), key `0` throws
(3), a close callback runs twice (4), `closeSnackbar()` leaves the queue (5), the autoHide timer
runs while the user is on the snackbar or the window is blurred (6), a callback after the provider
unmounted (7), and a `maxSnack` callback inside an updater (8). The model found 1 to 7; 8 was found by
reading and is dev-only. Four are described by upstream issues or pull requests (1 in part, 2, 5, 6c);
the others are not reported in this form.

Everything is in [`examples/notistack/`](../../examples/notistack).

## What was modelled

Sources: `src/SnackbarProvider/SnackbarProvider.tsx` (343 lines: `enqueueSnackbar`,
`handleDisplaySnack`, `processQueue`, `handleDismissOldest`, `handleEnteredSnack`,
`handleCloseSnack`, `closeSnackbar`, `handleExitedSnack`), `src/SnackbarItem/SnackbarItem.tsx`
(143) and `Snackbar.tsx` (127), the timers of `src/transitions/Transition/Transition.tsx`
(319) and `createChainedFunction.ts` (34): about 970 lines read. The model covers the provider, the item, `Snackbar` and the timeouts of `Transition`.

| in notistack | in `Notistack.tla` |
|---|---|
| `SnackbarProvider`, a class with `state = { snacks, queue }`, and each reducer that is the updater of a `setState` | the `Provider` class with one field `st`; the reducers are `Apply` (`Upd`): `enq`, `entered`, `close`, `exited` |
| `enqueueSnackbar`, `closeSnackbar(key)`, `closeSnackbar()`, imported from `useSnackbar()` or from the module | events of `App`, which also unmounts the provider; they read `this.state` through a mirror, written in `componentDidUpdate` |
| `preventDuplicate`, `persist`, `maxSnack`, `requestClose`, `entered`, `open` | the fields of a snack; `Prevent`, `PersistKeys`, `MaxSnack` |
| `SnackbarItem` with `Snackbar`, `Slide` and `Collapse` | one `Item` per snack, keyed by the enqueue number: a layout effect that starts or cancels the Slide's timeout, tasks `enter`, `exit`, `col` (the 125 ms) and `cexit`, which call `handleEnteredSnack` and `handleExitedSnack` through the chained callbacks |
| `Snackbar`'s autoHide timer, `handlePause`, `handleResume`, the `focus` and `blur` listeners | effects `auto` and `win`, task `auto`, events `enter`, `leave`, `blur`, `focus` |
| `createChainedFunction`'s `if (snackbarId && ...)` | `Chained(k)`: no key is passed on for key `0` |
| a callback that throws | `world.threw` (no model of errors, [#71](https://github.com/soasme/React.tla/issues/71)) |

**Not modelled:** the delays of the timers (React.tla has no clock, [#38](https://github.com/soasme/React.tla/issues/38),
[#75](https://github.com/soasme/React.tla/issues/75)); `anchorOrigin` and the containers, `content`,
`variants` and icons, `domRoot`, `onEnter` and `onExit`; what a user's `onClose` does (it is counted);
the `onClose` that `handleDismissOldest` calls inside a `setState` updater, which React runs twice
under StrictMode ([#74](https://github.com/soasme/React.tla/issues/74); bug 8 is checked in real
React only); a window event that reaches two snacks at once ([#40](https://github.com/soasme/React.tla/issues/40): the timer scenarios have at most one snack that listens);
React's handling of two siblings with one key ([#110](https://github.com/soasme/React.tla/issues/110): the model keys items by enqueue number, the code by `snack.id`; the repro
tests run the code's keys); the length of the time a timer has left (`autoHideDuration * 0.5` after a pause).

Gaps in React.tla met on the way: new, [#110](https://github.com/soasme/React.tla/issues/110) (duplicate keys among
siblings) and [#111](https://github.com/soasme/React.tla/issues/111) (a class reads `this.props` when its timer fires; the model copies the props into the world in a layout effect). Existing:
[#71](https://github.com/soasme/React.tla/issues/71), [#74](https://github.com/soasme/React.tla/issues/74),
[#75](https://github.com/soasme/React.tla/issues/75), [#76](https://github.com/soasme/React.tla/issues/76) (the items call the provider's `setState` through a pointer in the world),
[#38](https://github.com/soasme/React.tla/issues/38), [#40](https://github.com/soasme/React.tla/issues/40),
[#87](https://github.com/soasme/React.tla/issues/87).

### Choices that cut what the model can do

* Tasks and the user's events do not overtake React: a timer, a hover or a blur happens only when React has no
  render or effect left (`ACTION_CONSTRAINT Waits`; [#87](https://github.com/soasme/React.tla/issues/87)). Without it the checker
  reports a mouse event between a `setState` of a timeout and its render.
* The app's calls (`enqueueSnackbar`, `closeSnackbar`) are not held back: several in a row, before React renders, is how an app
  calls them and how batching shows.
* A `mouseleave` follows a `mouseenter`, a `focus` follows a `blur` (without, `leave` or `focus` events from nowhere give violations that a browser does not).
* A `blur` or `focus` reaches a snack only when no other snack listens (see above).
* Key `0` is the string `"0"`: TLC does not compare a string with a number.

## Invariants

| invariant | in React terms |
|---|---|
| `NoLostSnack` | at rest, a snack the app enqueued and did not close is in the provider's `snacks` or `queue` until its own exit has finished |
| `OneCloseCall` | the library does not call `onClose` again for a snack it has told the app about (timeout, the close request that the Slide finishes, the pointer leaving); the app's own `closeSnackbar` calls are not counted against it |
| `NoThrow` | no callback of the library throws |
| `NoDropForClosing` | `preventDuplicate` drops an enqueue only when a snack with that key stays on screen |
| `CloseAllEmptiesQueue` | after `closeSnackbar()`, no snack that the app closed is left in the queue |
| `QueueDrains` | when no timer is left, nothing waits in the queue |
| `TimerFollowsUser` | the autoHide timer of an open snack runs exactly when the pointer is not over it and the window has focus |
| `NoCallbackAfterUnmount` | the app's `onClose` is not called by a `closeSnackbar` after the provider unmounted |

All are checked at rest (`Quiescent`). Each invariant fails on a real bug below, except `QueueDrains`, which
holds. To see that it can fail, `handleExitedSnack` was changed in a copy of the model to skip `processQueue`: `QueueDrains` is
violated (a snack waits in the queue for ever).

## Bugs

Counterexamples are from Manyan; the steps are what the app, the user, the timers and React do, in order.
Each scenario is a line of `examples/notistack/scenarios.sh`. All four combinations of React 18 or 19
and StrictMode on or off give the same result for each check below. The repro tests are in
`examples/notistack/repro/repro.test.mjs`; the output is from `REPRO_DIR=react-19.3.1 node --test
repro.test.mjs`, and React 18.3.1 gives the same, with and without `STRICT=1`.

### 1. A key reused while the old snack is still around: the new one is lost · medium

*Invariant:* `NoLostSnack`. *Scenarios:* `keyreuse` (21 states), `queuekey` (13). *Source:* `SnackbarProvider.tsx`
`handleExitedSnack` (`snacks.filter((item) => item.id !== key)`) and `handleCloseSnack`
(`queue.filter((item) => item.id !== key)`): both drop every snack with that id.

Steps, `keyreuse`: `enqueueSnackbar('first', {key: 'a'})`; the snack enters. `closeSnackbar('a')`: `open: false`, the Slide
exits. `enqueueSnackbar('second', {key: 'a'})` while the first still leaves: `maxSnack` is not reached, so
`second` goes into `snacks` next to the first (two entries with id `a`). The first one's Collapse
finishes and calls `handleExitedSnack('a')`, which removes both. `second` is gone from the state, after it was
accepted, with no error, and the screen shows nothing.

Steps, `queuekey` (`maxSnack: 1`): `enqueueSnackbar('first', {key: 'a'})`, then `enqueueSnackbar('second', {key: 'a'})`
in the same tick. The second waits in the queue, and the first is asked to close (`requestClose`) before it has entered.
When its Slide enters, `handleEntered` calls `handleClose(null, 'instructed', 'a')`, whose queue filter removes the second
(same id).

Repro: `bug 1a` closes `a`, waits 5 ms and enqueues `a` again; `bug 1b` enqueues `a` twice with `maxSnack: 1`.

```
not ok 1 - bug 1a key reused while the first snack exits: the new snack is removed with it (NoLostSnack)
  + actual - expected   + []   - [ 'second' ]
not ok 2 - bug 1b key reused while the first snack waits to enter, maxSnack 1: the queued snack is dropped (NoLostSnack)
  + actual - expected   + []   - [ 'second' ]
```

React 18 and 19 also log `Encountered two children with the same key, 'a'` in 1a.

Severity: medium. A lost update: an app that gives a snack a fixed key (one "saving" status snack) and
closes and re-enqueues it shows nothing the second time. The window in 1a is the exit, about 500 ms with the default
transitions (195 ms of Slide, 125 ms, 175 ms of Collapse).

Upstream: not reported in this form. Related open issue [#605](https://github.com/iamhosseindhv/notistack/issues/605)
(`closeSnackbar('test')` followed by `enqueueSnackbar` with the same key and `preventDuplicate`: the new snack does not
show).

### 2. `preventDuplicate` drops an enqueue for a snack that is closing · medium

*Invariant:* `NoDropForClosing`. *Scenario:* `prevent` (10 states). *Source:* `enqueueSnackbar`'s updater
(`inView = state.snacks.findIndex(compareFunction) > -1`, no look at `open` or `requestClose`).

Steps: `enqueueSnackbar('first', {key: 'a'})`; `closeSnackbar('a')`; `enqueueSnackbar('second', {key: 'a', preventDuplicate: true})`
while the first leaves. The first is in `snacks` with `open: false`, so the updater returns the state unchanged. The
first leaves, and `second` never appears.

Repro: `bug 2`.

```
not ok 3 - bug 2 preventDuplicate with a key: an enqueue is dropped for a snack that is closing (NoDropForClosing)
  + actual - expected   + []   - [ 'second' ]
```

Control: a duplicate of a snack that stays is dropped, as documented (passes).

Severity: medium. A lost update in the window of the exit, with no error.

Upstream: open issue [#550](https://github.com/iamhosseindhv/notistack/issues/550) ("Enabling preventDuplicate causes enque to be ignored
during close animation"), also [#605](https://github.com/iamhosseindhv/notistack/issues/605).

### 3. Key `0`: the transition callbacks get no key and throw · high

*Invariant:* `NoThrow`. *Scenario:* `key0` (8 states). *Source:* `utils/createChainedFunction.ts`
(`if (snackbarId && argums.indexOf(snackbarId) === -1)`) against `utils/index.ts`
(`isDefined = !!value || value === 0`).

Steps: `enqueueSnackbar('zero', {key: 0})`. `enqueueSnackbar` accepts 0 (`isDefined`). The
Slide's enter timeout fires `onEntered`, a chain of functions made with `createChainedFunction(..., snack.id)`. A falsy id is not
appended, so `handleEnteredSnack(node, isAppearing)` gets `key === undefined` and throws
`handleEnteredSnack Cannot be called with undefined key`, inside a `setState` callback during the commit. With no
error boundary React unmounts the root (the whole app, not only the provider); the snack never reaches `entered`. The exit path throws
the same way in `handleExitedSnack`, so with a boundary that keeps the app alive the snack stays in `snacks` for ever and
takes a place of `maxSnack` (this second path is from reading the code; the test has no boundary).

Repro: `bug 3`: enqueue with key 0 and wait 300 ms. On React 19 the error reaches `window`'s `error` event; on React 18 it is also rethrown, and node's test
runner reports it as an uncaught exception.

```
not ok 4 - bug 3 key 0: onEntered and onExited get no key and throw (NoThrow)
  + actual - expected   + [ 'handleEnteredSnack Cannot be called with undefined key' ]   - []        (React 19.3.1)
  failureType: 'uncaughtException'  error: 'handleEnteredSnack Cannot be called with undefined key'   (React 18.3.1)
```

Severity: high. A crash of the app for a key that the library says it accepts: the changelog lists "EnqueueSnackbar supports snackbar with key
zero" ([#318](https://github.com/iamhosseindhv/notistack/pull/318)) and `isDefined` has a case for 0.

Upstream: not reported in this form. The closed issues [#484](https://github.com/iamhosseindhv/notistack/issues/484) ("Key with value 0
treated as undefined") and [#509](https://github.com/iamhosseindhv/notistack/issues/509) ("Support 0 as snackbar key") are about `isDefined`;
`createChainedFunction` still skips a falsy id in 3.0.2.

### 4. `onClose` is called again for a snack that is already closing · low

*Invariant:* `OneCloseCall`. *Scenario:* `twice` (10 states; the shortest trace is (c)). *Source:* `SnackbarItem.tsx` `handleEntered`
(calls `handleClose(null, 'instructed', id)` when `requestClose` is set); `Snackbar.tsx` `handleResume` (starts the timer on
`mouseleave` for a snack that is not `open`) and its timer effect (cleared when `open` changes, not when `requestClose` does).

Steps (a): `enqueueSnackbar('x', {onClose})`; before the Slide has entered, `closeSnackbar(key)` calls `onClose(null, 'instructed')`
and sets `requestClose`. The Slide enters, and `handleEntered` calls `handleClose` again: `onClose(null, 'instructed')` a second time, and the
provider's `onClose` too. Steps (b): the pointer is over a snack, `closeSnackbar(key)` closes it, and the pointer leaves
while it exits: `handleResume` starts a timer that calls `onClose(null, 'timeout')` for a snack that was closed. A Steps (c): the autoHide timer
is still running when `closeSnackbar` is called before the Slide has entered (the timer effect clears it when `open` changes, not when `requestClose` is set), so it
fires `onClose(null, 'timeout')`, and then `handleEntered` calls `onClose(null, 'instructed')`: three calls.

Repro: `bug 4a` (enter 150 ms, close at once), `bug 4c` (the same with `autoHideDuration: 100`: `instructed`, `timeout`, `instructed`), `bug 4b` (`autoHideDuration: 100`, hover, close, leave).

```
not ok 5 - bug 4a closeSnackbar before the snack has entered: onClose runs twice (OneCloseCall)
  + actual - expected   + [ 'instructed', 'instructed' ]   - [ 'instructed' ]
not ok 6 - bug 4c closeSnackbar before the snack has entered: its autoHide timer still fires onClose (OneCloseCall)
  + actual - expected   + [ 'timeout', 'instructed' ]   (after the 'instructed' of the call)
not ok 7 - bug 4b the pointer leaves a snack that is closing: onClose runs again, with "timeout" (OneCloseCall)
  + actual - expected   + [ 'instructed', 'timeout' ]   - [ 'instructed' ]
```

Severity: low. An app that counts closes or runs side effects in `onClose` sees them twice, in a narrow window (the 225 ms of
the enter, or the exit).

Upstream: not reported.

### 5. `closeSnackbar()` with no key leaves the queue · medium

*Invariant:* `CloseAllEmptiesQueue`. *Scenario:* `closeall` (11 states). *Source:* `handleCloseSnack`:
`queue: queue.filter((item) => item.id !== key)` with `key === undefined` removes nothing.

Steps (`maxSnack: 1`): `enqueueSnackbar('a')`, `enqueueSnackbar('b')`, `enqueueSnackbar('c')`: `b` and `c` wait in the queue and
`a` is asked to close. The app calls `closeSnackbar()` to dismiss everything. `a` leaves, `b` takes its place and is dismissed for `c`, and
`c`, a notification the app dismissed, appears and stays.

Repro: `bug 5`.

```
not ok 8 - bug 5 closeSnackbar() with no key leaves the queue: a queued snack appears afterwards (CloseAllEmptiesQueue)
  + actual - expected   + [ 'c' ]   - []
```

Control: `closeSnackbar('b')` removes the queued `b` and `c` still shows (passes).

Severity: medium. An old notification is shown after the app dismissed all of them (a log-out or a route change that clears the snackbars).
The `onClose` documentation says the key is `undefined` when "the user requested all the snackbars to be closed".

Upstream: open pull request [#629](https://github.com/iamhosseindhv/notistack/pull/629) ("fix: clear queued notifications when closing all
snackbars", 2026-12-16), no issue. Related open [#204](https://github.com/iamhosseindhv/notistack/issues/204).

### 6. The autoHide timer runs while the user is on the snackbar or the window is blurred · low

*Invariant:* `TimerFollowsUser`. *Scenario:* `timer` (8 states). *Source:* `Snackbar.tsx`: one timer, `handlePause` clears it and
`handleResume` starts it, from `mouseenter`, `mouseleave`, window `blur` and window `focus`; no count of who paused it.

Steps (a): the pointer enters the snack (paused); the window blurs; the window gets focus back: `handleResume` starts the
timer while the pointer is still on the snack, and it closes under the pointer. Steps (b): pointer enters, window blurs, the pointer leaves: `handleResume`
starts the timer in a window with no focus. Steps (c): the window is blurred, and the app enqueues a snack: the timer starts at once,
because the listeners only react to a `blur` event that has already happened, and the snack expires in the background window.

Repro: `bug 6a`, `bug 6b`, `bug 6c` (`autoHideDuration: 150`, wait 900 ms).

```
not ok 9 - bug 6a the window regains focus while the pointer is over a snack: its timer restarts (TimerFollowsUser)
  + actual - expected   + []   - [ 'x' ]
not ok 10 - bug 6b the pointer leaves while the window is blurred: the timer restarts (TimerFollowsUser)
  + actual - expected   + []   - [ 'x' ]
not ok 11 - bug 6c a snack enqueued while the window is blurred closes by its timer (TimerFollowsUser; upstream #282, closed)
  + actual - expected   + []   - [ 'x' ]
```

Controls: hovering alone, and a blurred window alone, keep the snack; leaving or focusing back later closes it (passes).

Severity: low. The snack closes at a moment the user chose to keep it open or could not see it, and they must hover and
switch windows to meet it.

Upstream: 6c is [#282](https://github.com/iamhosseindhv/notistack/issues/282) (closed). 6a and 6b are not reported.

### 7. `closeSnackbar` after the provider unmounted still calls `onClose` · low

*Invariant:* `NoCallbackAfterUnmount`. *Scenario:* `unmount` (11 states). *Source:* `closeSnackbar` (reads `this.state.snacks`, calls
`toBeClosed.onClose`, then `handleCloseSnack`, which calls `this.props.onClose`) and the exported `closeSnackbar`, which keeps pointing at the
last instance (not tested). The class has no `componentWillUnmount`.

Steps: a snack is shown, the app unmounts the provider, and then calls `closeSnackbar('k')` (from the context or from the module's export). The instance still
holds its last state, so the snack's `onClose` and the provider's `onClose` run, from a component that is gone.

Repro: `bug 7`.

```
not ok 12 - bug 7 closeSnackbar after the provider unmounted still calls onClose (NoCallbackAfterUnmount)
  + actual - expected   + [ ['snack', 'instructed'], ['provider', 'instructed'] ]   - []
```

Severity: low. A callback into app code after teardown (route change, test cleanup); the `setState` that follows is a no-op.

Upstream: not reported. The nearest is the closed pull request [#173](https://github.com/iamhosseindhv/notistack/pull/173) ("Prevent processing on unmount").

### 8. `maxSnack` calls `onClose` inside an updater, so StrictMode calls it twice · low

*Not found by the model* ([#74](https://github.com/soasme/React.tla/issues/74)); found by reading `handleDismissOldest`, which
calls `item.onClose(null, 'maxsnack', item.id)` and `this.props.onClose(...)` from the function that `enqueueSnackbar` and `handleExitedSnack` pass to `setState`.

Steps: `maxSnack: 1`; a snack is shown and entered; the app enqueues a second one. In development under `<StrictMode>` React
calls the updater of a class `setState` twice, so `onClose(null, 'maxsnack', 'k1')` runs twice.

Repro: `bug 8`. It passes without `STRICT=1`, and fails with it, on both versions.

```
not ok 13 - bug 8 maxSnack closes the oldest inside an updater: onClose runs twice under <StrictMode> only (found by reading)
  + actual - expected   + [ 'maxsnack', 'k1' ]       (STRICT=1, React 18.3.1 and 19.3.1)
```

Severity: low. Development only; production runs the updater once (a rebase of the update can run it again).

Upstream: not reported.

## No bug found

Under the bounds of `scenarios.sh`, all four combinations:

* `QueueDrains` holds with `persist` on one of two keys, `maxSnack: 1`, four calls (scenario `persist`): the queue is processed after
  every exit.
* `NoLostSnack` holds in the same scenario, where each key is enqueued once: `maxSnack`, `persist` and the dismissal of the oldest
  do not lose a snack that has its own key. The bugs of 1 need two snacks with one id.
* Real React agrees on the controls: a new key while another snack exits, a duplicate of a snack that stays,
  autoHide closing a snack with one `onClose('timeout')`, hover and blur keeping a snack, and `closeSnackbar(key)` on a queued
  snack. All pass on both versions.

With the changes below (`NotistackFixed.cfg`, `MODEL=NotistackFixed ./scenarios.sh`) every invariant of every scenario holds in all four combinations.

Bounds: keys `"a"` (and `"0"`, `"b"` where a scenario says), one to four calls of the app (`MaxOps`), up to four pointer or
window events (`MaxUi`), `maxSnack` of 1 or 3, one provider. A pass is "no violation within these bounds". The scenarios with the pointer and the window use one open snack
at a time.

## Suggested changes (in the model as `Fixes`)

| fix | change |
|---|---|
| `exit` | `handleExitedSnack` removes the snack by its own enqueue number, not by `id` (bug 1); the same for the queue filter of `handleEntered`'s close (`once`) |
| `once` | `handleEntered` closes this snack (`open: false`) without calling the public `onClose` again or filtering the queue; the autoHide timer effect depends on `requestClose` and stops when it is set (bugs 1b and 4) |
| `prevent` | `preventDuplicate` ignores a snack with that key that is closing (bug 2) |
| `key0` | `createChainedFunction` tests `snackbarId !== undefined`, not truthiness (bug 3) |
| `all` | `closeSnackbar()` empties the queue (bug 5) |
| `timer` | no timer starts for a closing snack, while the window is blurred, or on `focus` while the pointer is over the snack (bugs 4b and 6) |
| `unmount` | `closeSnackbar` does nothing after `componentWillUnmount` (bug 7) |

Bug 8 is the updater: call `onClose` from the reducer's result (after the state update) and not inside it. The model has no fix for it.

## Model mistakes met on the way

* The first model gave the provider hooks. A class has none, so the mirror of `this.state` never ran, `closeSnackbar` never found its
  snack, and `OneCloseCall` held at three calls; the mirror is now written in `componentDidMount` and `componentDidUpdate`.
* The first `TimerFollowsUser` counted a snack that had already been asked to close (`requestClose`) with a timer that had fired; it is excluded.
* `focus` and `leave` events from nowhere reported timers that restart for no cause. A `leave` now follows an `enter` and a `focus` a `blur`.
* The first `OneCloseCall` counted the app's own second `closeSnackbar(key)`. It now counts only a call that the library makes for a snack it has
  already told the app about.
* A hover or blur between a `setState` and its render gave a restart of a timer that the fix stops in the next render. The user's events
  now wait for React (`UiWaits`).
* A window `blur` event offered by a closing snack that no longer listens reached no other snack's timer. Two listening snacks are left out of the model (see above).
* The first model with `persist` (`Keys = {"a", "b"}`) reported a lost snack. The cause was two enqueues of `"a"` (bug 1b), not `persist`. `Distinct` keeps each key to one enqueue in that scenario.

## Rerun

```sh
node tests/models.mjs                                    # from the repo root: all models, as CI does
cd examples/notistack
./scenarios.sh                                           # the scenarios, 4 combinations each
./scenarios.sh keyreuse                                  # one of them
MODEL=NotistackFixed ./scenarios.sh                      # with the changes: all hold
cd repro && npm run install:all && npm test              # real React 18.3.1 and 19.3.1
```

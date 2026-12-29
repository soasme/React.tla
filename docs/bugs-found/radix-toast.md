# @radix-ui/react-toast 1.3.8

Project: [radix-ui/primitives](https://github.com/radix-ui/primitives), package `@radix-ui/react-toast` 1.3.8 (the `latest` on npm), source `packages/react/toast/src/toast.tsx` at the release commit [`ae67d89`](https://github.com/radix-ui/primitives/tree/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src) (`ae67d893d5baa65cd3fd155447dce618f0ab3802`), MIT license. Checked with React.tla 0.2.0 and Manyan 0.38.0, under React 18 and 19, StrictMode on and off. Line numbers below are of that file at that commit.

Files: [examples/radix-toast](../../examples/radix-toast).

## Why this part

`toast.tsx` is 1087 lines. The model covers roughly 500 of them, where the timing is: the close timer of `ToastImpl` and its pause and resume, the native listeners of `ToastViewport` and the state they share through `ToastProvider`. A timer, a flag shared by every toast, listeners bound in effects and a `CustomEvent` between components are where a React component goes wrong when two things happen in an order the author did not try. Swipe, the announcer and the tab order are mostly DOM geometry and focus, which React.tla does not model.

## What the model covers

`RadixToast.tla`. The page is the Provider; its children are one `Viewport` and one `Toast`, which holds `ToastImpl`.

* `ToastProvider` ([:125-:170](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L125-L170)): `viewport`, `toastCount`, `isClosePausedRef`. `onViewportChange`, `onToastAdd` and `onToastRemove` go through `scheduleUpdate`, that is `startTransition`.
* `ToastViewport` ([:215](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L215), [:249-:300](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L249-L300)): the ref callback that reports the node, and the effect that, while `toastCount > 0`, binds `focusin`, `focusout`, `pointermove`, `pointerleave` on the wrapper and `blur`, `focus` on the window, and resets `isClosePausedRef` when there are no toasts. `handlePause` and `handleResume` dispatch the `toast.viewportPause` and `toast.viewportResume` custom events on the viewport node.
* `ToastImpl` ([:537-:632](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L537-L632)): `startTimer`, the effect that listens for the two custom events on the viewport node and does the remaining-time bookkeeping (`closeTimerStartTimeRef`, `closeTimerRemainingTimeRef`), the effect that restarts on `open` and `duration`, the cleanup on unmount, and the count effect.
* `Toast` (the Root, [:455-:490](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L455-L490)): `useControllableState` (uncontrolled: `onOpenChange` runs in an effect; controlled: at once), and `Presence` as "unmount when closed", or "stay mounted" with `ForceMount`.
* Escape ([:688](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L688-L702), [:712](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L712)): `onEscapeKeyDown` called from the `DismissableLayer` and from the `li`'s `onKeyDown`.
* The clock and the user: `Date.now()` as a counter of ticks, `setTimeout` as a world timer with an event that fires when it is due, and the user's pointer, focus and window focus as world state that the native listeners see only while their effect has bound them. Pointer, focus, window blur and focus, a Viewport that leaves or gets a new key, a Toast that leaves and comes back, a change of `duration` (to `Infinity` and back), and Escape are the user's and the page's actions. Time, a timer and a user action wait until React has no work left.

Left out: swipe (`pointerStart`, `Move`, `End`, `Cancel`) and its custom events, the announcer, the focus proxies and the Tab order, the hotkey beyond moving focus into the viewport, the stack of `DismissableLayer`s (one toast), several toasts at once, `type`, the exit animation beyond `ForceMount`, and the order in which a browser fires `focusout`, `blur` and `focus` together. The DOM events are dispatched one at a time in the order the model picks, so a bug that needs a particular order of browser events is reproduced by dispatching those events in that order; I did not check that a browser dispatches them so.

## Invariants

| Invariant | Says | Why |
|---|---|---|
| `NotRunningWhileHeld` | at rest, the close timer runs only while the pointer is not over the viewport, the focus is not in it, and the window has focus | the docs: the timer pauses on hover, on focus and on window blur |
| `NotStuck` | at rest, an open toast that is on the screen, not held, with a finite duration, has a running timer | the toast closes after `duration` |
| `NoEarlyClose` | a toast is closed by its timer only after it had its `duration` open, on the screen and not held | `duration`: "time in milliseconds that toast should remain visible for" |
| `EscapeOnce` | `onEscapeKeyDown` is called once for each Escape | |
| `NoTimerAfterUnmount` | at rest, no timer and no listener outlives `ToastImpl` | |
| `CountMatches` | at rest, `toastCount` is the number of mounted `ToastImpl` | |

Six bugs. I confirmed each in real React 18.3.1 and 19.3.1, in jsdom, with `@radix-ui/react-toast` 1.3.8 from npm, with and without StrictMode (20 failing tests of 34 on each React; the other 14 are controls and pass). `NoTimerAfterUnmount` and `CountMatches` hold, with everything the user can do, `Controlled` and `ForceMount` on and off, and the Viewport after the Toast, with 4 user actions.

| # | Bug | Severity | Upstream |
|---|---|---|---|
| 1 | A pause that comes when the whole duration has passed leaves `remaining` at 0, and the toast never closes | low | not reported upstream |
| 2 | One flag for the pointer, the focus and the window: the first to end resumes the timer while the others still hold | medium | not reported upstream |
| 3 | A toast that appears while the window has no focus, or the focus is in the viewport, is not held | medium | not reported upstream |
| 4 | A Viewport that remounts while the toasts are paused leaves them paused for ever | medium | not reported upstream (related: [#3355](https://github.com/radix-ui/primitives/issues/3355), [#4400](https://github.com/radix-ui/primitives/pull/4400)) |
| 5 | The timer runs while no Viewport is there, and closes a toast nobody saw | low | not reported upstream |
| 6 | `onEscapeKeyDown` is called twice for an Escape in a focused toast | low | not reported upstream (related: [#2906](https://github.com/radix-ui/primitives/issues/2906)) |

I searched the issues and pull requests of radix-ui/primitives with `gh api search/issues` for `toast` with `pause`, `resume`, `hover`, `focus`, `blur`, `viewport`, `escape`, `isClosePausedRef`, `remaining time`, `background tab`, and read the hits. Closed ones near this code: [#2233](https://github.com/radix-ui/primitives/issues/2233) and [#3926](https://github.com/radix-ui/primitives/pull/3926) (`remaining` after a pause when `duration` changes), [#3355](https://github.com/radix-ui/primitives/issues/3355) and [#4400](https://github.com/radix-ui/primitives/pull/4400) (the flag stays set when the last toast leaves while paused; the reset at `:252` is that fix), [#4458](https://github.com/radix-ui/primitives/pull/4458) (`duration` to `Infinity`). None of them is one of the six.

## Bugs

### 1. A pause when the duration has just passed: `remaining` is 0 and `startTimer(0)` does nothing

Severity: low. It needs the pointer, the focus or the window to change in the same millisecond that the timer is due and before its callback runs. A toast that gets there stays open until the page closes it: it has no timer. The next pause and resume closes it at once (`remaining` is then negative), and so would `open` or `duration` changing.

Upstream: not reported. Related, closed: [#2233](https://github.com/radix-ui/primitives/issues/2233), [#3926](https://github.com/radix-ui/primitives/pull/3926).

Cause: `handlePause` ([:591](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L591-L596)) subtracts the time that has passed from `remaining` and clears the timeout. If the whole duration has passed, `remaining` is 0. `handleResume` then calls `startTimer(0)`, and `startTimer` returns for a falsy duration ([:575](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L572-L581)). When the time that has passed is larger than the duration, `remaining` is negative, and `setTimeout` with a negative delay closes the toast at once, so only the exact millisecond is lost.

Counterexample from `RadixToast.tla` (`Hover` only, `NotStuck`):

```
1. mount: the timer is set for now + 2; the viewport and the count are committed
2. tick, tick: now is the time the timer is due, its callback has not run yet
3. user: pointermove       handlePause: remaining = 2 - 2 = 0, the timer is cleared
4. user: pointerleave      handleResume: startTimer(0): no timer
5. at rest: the toast is open, on the screen, not held, and has no timer
```

Reproduction, `repro.test.mjs`, "pause at the end of the duration" (the control, a pause one millisecond later, passes):

```
$ npm run react:19 && npm test
✖ strict=false: pause at the end of the duration, the pause comes in the ms the timer is due
  'still open 60 s after the pointer left; onOpenChange calls: []'
```

The same message on React 18.3.1, and with StrictMode.

Fix: let `startTimer` start a timer for a duration of 0 (`if (duration === undefined || !Number.isFinite(duration)) return;`), or clamp `remaining` to at least 1. In the model, `Fix = {"zero"}`.

### 2. One flag for the pointer, the focus and the window

Severity: medium. The docs say that hover and focus pause a toast. A toast with an action (an "Undo" button) closes while the keyboard focus is in it, or while the pointer is over it, after another source ended. The user loses the toast while using it. The next `pointermove` pauses it again, so a pointer user can recover; a keyboard user whose focus is on the toast cannot move the pointer.

Upstream: not reported.

Cause: the viewport effect ([:249](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L249-L300)) has one boolean, `isClosePausedRef`, and six listeners that set it. `focusout` to outside the wrapper, `pointerleave` with the focus outside, and the window `focus` call `handleResume` whatever the others say. `pointerleave` checks the focus; `focusout` does not check the pointer, and the window `focus` checks neither.

Counterexamples from `RadixToast.tla`, each `NotRunningWhileHeld`:

```
Hover + Focus:   pointermove (paused) -> focus in the toast -> focus leaves the wrapper
                 handleResume runs: the timer runs with the pointer over the toast
Hover + Blur:    pointermove (paused) -> window blur (no-op, already paused) -> window focus
                 handleResume runs: the timer runs with the pointer over the toast
Focus + Blur:    focus in the toast (paused) -> window blur -> window focus
                 handleResume runs: the timer runs with the focus in the toast
```

Reproduction, "the toast stays while it is still held", three tests (and two controls that pass: one source on its own pauses, and resumes when it ends):

```
✖ strict=false: pointer over, focus in then out, the toast stays while it is still held
  'the toast closed while the pointer is still over it or the focus is still in it'
✖ strict=false: pointer over, window blur then focus, the toast stays while it is still held
✖ strict=false: focus in, window blur then focus, the toast stays while it is still held
```

The test dispatches the events in that order. A browser fires some of them together (a window blur also moves the focus out of the element); I did not check the order in a browser.

Fix: keep a set of the sources that hold (pointer inside, focus inside, window blurred) and resume only when it is empty. In the model, `Fix = {"held"}`.

### 3. A toast that appears while it is held is not held

Severity: medium. A toast that a background task shows while the tab or window has no focus runs its whole `duration` and closes before the user comes back. For a toast that is the only report of a result (a failed save), the message is lost. The same happens with the focus in the viewport (the hotkey, F8) when the first toast appears.

Upstream: not reported.

Cause: the listeners are bound only `while hasToasts`, and nothing reads the state of the window, the pointer or the focus when a toast appears. `isClosePausedRef` starts `false`, the open effect of `ToastImpl` ([:606](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L606-L620)) starts the timer when it is `false`, and the `blur` that happened before is gone.

Counterexample (`Blur` and `Hide`, `NotRunningWhileHeld`):

```
1. toast is hidden by the page: toastCount 0, the viewport removes its listeners
2. window blur            no listener: nothing happens
3. the page shows a toast  isClosePausedRef is false, so the timer starts
4. at rest: the timer runs, the window has no focus
```

Reproduction, "a toast that appears while the window is blurred" and "while the focus is in the viewport":

```
✖ strict=false: a toast that appears while the window is blurred stays until the window has focus
  'the toast closed after its duration while the window has no focus'
✖ strict=false: a toast that appears while the focus is in the viewport stays
  'the toast closed after its duration while the focus is in the viewport'
```

The control (a window blur after the toast appeared) keeps the toast open.

Fix: when the viewport binds its listeners, set `isClosePausedRef` from `document.hasFocus()`, whether `wrapper.contains(document.activeElement)` and `wrapper.matches(':hover')`, and let the open effect read the same. In the model, `Fix = {"mount"}`.

### 4. A Viewport that remounts while the toasts are paused leaves them paused for ever

Severity: medium (a stuck toast). Every open toast stays on the screen, and the new toasts too, until a pointer or the focus passes through the new viewport and leaves it. `isClosePausedRef` is the Provider's, so it outlives the Viewport. A Viewport remounts with a new `key`, or because the page renders it conditionally (a route change, a layout switch).

Upstream: not reported. Same flag, other path, closed: [#3355](https://github.com/radix-ui/primitives/issues/3355), [#4400](https://github.com/radix-ui/primitives/pull/4400), which reset it when the last toast leaves.

Cause: the effect at [:249](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L249-L300) resets the flag only for `!hasToasts`. A new Viewport finds `toastCount > 0` and `isClosePausedRef` true, binds its listeners, and nobody resumes: the pointer was over the old node, which is gone, and a `pointerleave` does not fire for a node that was removed. The timers were cleared at the pause.

Counterexample (`Hover` and `Remount`, bug 1 fixed so that it does not show, `NotStuck`):

```
1. user: pointermove         handlePause: isClosePausedRef = true, the timer is cleared
2. page: Viewport gets a new key
                             the old node, with the pointer over it, is gone
3. the new Viewport commits  toastCount > 0, so it binds its listeners; the flag is still true
4. at rest: the toast is open, on the screen, not held, and has no timer
```

Reproduction, "remount of the Viewport, pointer over, then the Viewport remounts":

```
✖ strict=false: remount of the Viewport, pointer over, then the Viewport remounts
  'the toast is still open 60 s later, and nothing is holding it'
```

The control (the same remount with the pointer never over) closes the toast.

Fix: when a viewport binds its listeners, set `isClosePausedRef` from what is held now, and when `ToastImpl` starts listening on a new viewport, start or stop its timer by the same (`startTimer(remaining)` when not held). In the model, `Fix = {"swap"}`.

### 5. The timer runs while no Viewport is there

Severity: low. `ToastImpl` renders `null` until the Provider has a viewport node, but its effects run, and the open effect starts the timer. A toast whose Viewport mounts later (conditionally rendered, or behind a route) closes before it was ever visible, and `onOpenChange(false)` is called for it. A Viewport that goes away and comes back takes the toasts' time with it.

Upstream: not reported.

Cause: the open effect ([:606](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L606-L620)) depends on `open`, `duration` and `startTimer`, not on `context.viewport`. The component returns `null` at [:668](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L668) (`if (!context.viewport) return null`) after all its hooks.

Counterexample (`Remount`, `NoEarlyClose`):

```
1. mount, viewport and count committed; the timer is set for now + 2
2. tick                    1 tick on the screen
3. the page removes the Viewport (toggleVp): the toast is no longer on the screen; the timer stays
4. tick, tick              the timer is due
5. the timer fires: handleClose -> onOpenChange(false); the toast had 1 tick of 2 on the screen
```

With `LateViewport` the Viewport is not there from the start, and the same happens with no user action.

Reproduction, "a toast rendered before its Viewport" and "a Viewport that is away for the duration":

```
✖ strict=false: a toast rendered before its Viewport is shown for its duration once the Viewport is there
  'the Viewport appeared and the toast was gone; onOpenChange calls: [false]'
✖ strict=false: a Viewport that is away for the duration takes the toast with it
  'the toast was closed while no Viewport was there to show it; onOpenChange calls: [false]'
```

Fix: include `context.viewport` in the open effect's condition and dependencies, and in `handleResume`. In the model, `Fix = {"early"}`.

### 6. `onEscapeKeyDown` is called twice for one Escape

Severity: low. A handler that counts, logs or toggles on Escape (the prop is documented as "event handler called when the escape key is down") runs twice when the focus is in the toast. The toast itself closes once.

Upstream: not reported. Related, closed: [#2906](https://github.com/radix-ui/primitives/issues/2906) (Escape closed two toasts), whose fix (`isFocusInToast`, [:695](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L688-L702)) leaves the closing to the `li`'s `onKeyDown` and keeps calling the user's handler in both places.

Cause: `composeEventHandlers(onEscapeKeyDown, ...)` on the `DismissableLayer` ([:688](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L688)) calls the user's handler first, then decides not to close because the focus is in a toast. The `li`'s `onKeyDown` ([:710](https://github.com/radix-ui/primitives/blob/ae67d893d5baa65cd3fd155447dce618f0ab3802/packages/react/toast/src/toast.tsx#L710-L715)) calls it again and closes.

Counterexample (`Focus`, `Esc`, `EscapeOnce`): focus into the toast, then Escape: `escPress = 1`, `escCalls = 2`.

Reproduction, "Escape, focus in the toast":

```
✖ strict=false: Escape, focus in the toast: onEscapeKeyDown is called once
  onEscapeKeyDown calls: 2   (2 !== 1)
```

The control (the focus outside the toast) calls it once.

Fix: let the `li`'s handler not call the user's handler when the layer has already called it, or the layer's not call it for a target inside a toast. In the model, `Fix = {"esc"}`.

## What did not fail

With `Controlled` and `ForceMount` on and off, the Viewport after the Toast, `duration` changing to `Infinity` and back, a Toast that leaves and comes back, and up to 4 user actions: no timer and no listener outlives `ToastImpl` (`NoTimerAfterUnmount`), and `toastCount` equals the number of mounted `ToastImpl` (`CountMatches`), in React 18 and 19, StrictMode on and off. One thing the model shows and I did not count as a bug: a resume starts the timer of a toast that is closed but still mounted (`ForceMount`, or an exit animation). When it fires, `handleClose` calls `onClose` with the value already `false`, which calls no `onOpenChange`; it would move the focus to the viewport if the focus were in the toast, which the model does not have. With `Fix` set to the six changes, all six invariants hold in the same bounds. The changes are checked in the model only; I did not patch the package to run them in real React.

## Bounds, and what a pass says

`MaxEvents` is the number of user and page actions (2 to 4, see `run.sh`), `MaxNow` the number of ticks (3), `Dur` 2 ticks. A pass says no violation within those. Two choices cut behaviour: time, a timer and a user action wait for React to finish its work (a render and its effects take less than a millisecond; the user does not act between the first render of a toast and the commit of its count), and one toast. Each invariant was seen to fail: bugs 1 to 6 are the failures, and the other two fail when `ToastImpl`'s cleanup or the count effect is removed.

## Not modelled

Swipe and its custom events, the announcer and its timer, focus proxies and Tab order, the hotkey beyond focusing the viewport, more than one toast and the stack of dismissable layers, `type`, the exit animation (`Presence`) beyond `ForceMount`, `forwardRef`, and the order in which a browser orders `blur`, `focusout` and `focus`. Gaps in React.tla that I met: [#113](https://github.com/soasme/React.tla/issues/113) (name the root or a parent of an instance that is mounting) and [#114](https://github.com/soasme/React.tla/issues/114) (a custom DOM event to the listeners of other instances in one step); already open: [#38](https://github.com/soasme/React.tla/issues/38) (a clock), [#40](https://github.com/soasme/React.tla/issues/40), [#76](https://github.com/soasme/React.tla/issues/76), [#87](https://github.com/soasme/React.tla/issues/87), [#91](https://github.com/soasme/React.tla/issues/91).

## Rerun

```sh
cd examples/radix-toast
manyan -add https://github.com/soasme/React.tla
./run.sh                           # 160 model checks, exit codes compared with what is expected
npm install
for v in 18 19; do npm run react:$v && npm test; done    # 20 of 34 fail on each, on purpose
```

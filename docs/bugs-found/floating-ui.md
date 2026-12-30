# Floating UI (@floating-ui/react 0.27.20)

Project: [floating-ui/floating-ui](https://github.com/floating-ui/floating-ui), package `@floating-ui/react` 0.27.20 (tag `@floating-ui/react@0.27.20`, published 2026-07-11), commit [`12d9473`](https://github.com/floating-ui/floating-ui/tree/12d94738472e922e1b3fa31b02b2b61b9ed77e6a), MIT license. It uses `@floating-ui/react-dom` 2.1.10 and `@floating-ui/dom` 1.8.1. Checked with React.tla 0.2.0 and Manyan 0.38.1, under React 18 and 19, StrictMode on and off.

Files: [examples/floating-ui](../../examples/floating-ui).

## What the model covers

About 1,000 lines of the project: `useHover` (543 lines), `useFocus` (198), the `onOpenChange` of `useFloatingRootContext` (about 20 of its 80), and one timer and three outcomes of `safePolygon`, in `Hover.tla` (about 800 lines of code, without `safePolygon`'s geometry); and `useFloating` of `@floating-ui/react-dom` (203), in `Position.tla`. I chose them because they are where the timing of the package is: timers, listeners that effects add and remove, refs that outlive a render, and an async result that is written to state. The rest of the package (`FloatingPortal`, `FloatingTree`, `useDismiss`, `autoUpdate`) I read and left out, or checked by a test, as listed at the end.

`Hover.tla` models [`useHover`](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts) (543 lines), `safePolygon` ([safePolygon.ts](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/safePolygon.ts), its three outcomes and its 40 ms timer), [`useFocus`](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useFocus.ts), the Escape key of [`useDismiss`](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useDismiss.ts), and the `onOpenChange` and the `openchange` emitter of [`useFloatingRootContext`](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useFloatingRootContext.ts):

* The component `Tip` holds `open`, passes `onOpenChange: setOpen`, and renders a reference (a callback ref sets state, as `refs.setReference` does) and, while open, a floating element (the same). A page above it can hide and show it, and the reference can be replaced by another element (a new `key`).
* `useHover`'s effects with the dependencies and the closures they have: the `openchange` listener, the `<html>` `mouseleave`, the effect that adds `mouseenter`, `mouseleave` and the `once` `mousemove` to the reference and `mouseenter` and `mouseleave` to the floating element (it captures `open` and the floating element of its render), the layout effect that unbinds the handler when closed, and the effect whose cleanup runs on unmount and when the reference changes.
* Its refs, in the world: `timeoutRef`, `blockMouseMoveRef`, `handlerRef` with `unbindMouseMoveRef` (the `mousemove` listener on the document), `dataRef.openEvent`, and `useFocus`'s `blockFocusRef` and `timeoutRef`.
* `closeWithDelay`, `onReferenceMouseEnter`, `onReferenceMouseLeave`, `onScrollMouseLeave`, `onFloatingMouseLeave`, the timer of `delay.open` and `delay.close`.
* `safePolygon`: `hasLanded`, its own timer, and for a pointer that is on the reference or the floating element ("stay"), in the polygon ("stay" or "wait" 40 ms) or away ("close"). The geometry is not computed.
* The user: the pointer moves between the reference, the floating element, the gap between them and away (with `mouseleave`, `mouseenter` and then `mousemove` in the browser's order), focus and blur, Escape, and the app closing the popover itself. Timers fire at any time. User steps are taken when React is idle.

`Position.tla` models [`useFloating` of `@floating-ui/react-dom`](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react-dom/src/useFloating.ts) (203 lines) with `whileElementsMounted: autoUpdate` ([autoUpdate.ts](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/dom/src/autoUpdate.ts) as one subscription that any of its sources can poke): `update()` reading `referenceRef` and `floatingRef`, the result of `computePosition` written when it resolves, `isPositioned` and the `open` option, the layout effect that subscribes, `isMountedRef`, the reference and the floating element replaced, closing and hiding. `Async = TRUE` is a custom `platform` whose measurements finish in any order; with `Async = FALSE` the result is written before anything else happens, as with the platform of `@floating-ui/dom`.

Setups of `Hover.tla` (booleans `OD` = `delay.open` greater than 0, `CD` = `delay.close`, `Safe` = `handleClose: safePolygon()`, `Focus` = `useFocus`): C1 `OD, Safe, Focus` (a hover card), C2 `CD, Focus` (a tooltip), C3 `CD, Safe`, C4 `Safe`. Bounds: at most 5 user steps and 2 mounts. `Fixed = TRUE` applies the changes described under each bug.

## Invariants

| Invariant | Says | Why |
|---|---|---|
| `NoStuckOpen` | at rest, a popover that hover opened, with the pointer away and the reference not focused, has a timer or a handler left that will close it | `useHover` is "like CSS `:hover`" |
| `NoHandlerWhenClosed` | at rest, a closed popover has no `mousemove` listener of `safePolygon` on the document | the layout effect that unbinds it when `open` is false |
| `NoCallbackAfterUnmount` | no timer calls `onOpenChange` after the component unmounted | the effect that clears the timers on unmount |
| `NoPolygonTimerWhenClosed` | at rest, a closed popover has no `safePolygon` timer | |
| `NoCloseUnderPointer` | hover never closes the popover while the pointer is on the reference or the floating element (setups that let the pointer reach it: `Safe` or `CD`) | the point of `safePolygon` and `delay.close` |
| `CloseMeansOpen` | `onOpenChange(false)` is called only while the popover is open | **not counted**; see below |
| `PositionIsCurrent` | at rest, with nothing in flight, the position is that of the reference and floating element on screen | `useFloating` |
| `SubscribedToWhatIsOnScreen` | `autoUpdate` listens for exactly the elements on screen, and for nothing after they go | its cleanup |
| `ClosedIsNotPositioned` | a closed popover has `isPositioned` false | the `open` option ("`isPositioned` will be `false` initially on the next open") |

Six confirmed bugs, in `useHover` and its `safePolygon` and `useFocus` (five) and in `useFloating` (one). I confirmed each in real React 18.3.1 and 19.3.1, in jsdom, with `@floating-ui/react` 0.27.20 from npm, with and without StrictMode (16 bug tests fail on each; the 16 controls and the portal check pass). The model gave the same exit code on React 18 and 19, with StrictMode on and off, in each setup.

| # | Bug | Severity | Upstream |
|---|---|---|---|
| 1 | A popover waiting to close stays open for good when the reference element is replaced | medium | not reported |
| 2 | The timer of `delay.open` opens a popover that the app closed, with the pointer away | low | not reported |
| 3 | A pass over the reference that did not open the popover leaves a `mousemove` listener on the document | low | not reported (related: closed [#2118](https://github.com/floating-ui/floating-ui/pull/2118)) |
| 4 | `safePolygon`'s 40 ms timer outlives its handler: it calls `onOpenChange` after the unmount (4a), and closes a popover that opened again under the pointer (4b) | low | not reported (related: closed [#1705](https://github.com/floating-ui/floating-ui/issues/1705), [#1707](https://github.com/floating-ui/floating-ui/pull/1707)) |
| 5 | Two blurs in one tick leave a timer of `useFocus` that survives the unmount | low | not reported |
| 6 | With an async `platform`, `useFloating` can show the position of the reference that was replaced | low | not reported |

Upstream status is from `gh api search/issues` on `floating-ui/floating-ui` by keywords (hover, stuck open, safePolygon, timeout, unmount, blur, computePosition, stale), reading titles only. "Related" is by title and not confirmed.

## Bugs

### 1. A popover waiting to close stays open for good when the reference element is replaced

Severity: medium. The popover opened by hover stays on screen with the pointer elsewhere, until the user hovers the reference again or presses Escape. It needs the reference to be a new element during the wait: a new `key` on the reference, a list that remounts its rows, a conditional wrapper. The wait is `delay.close`, or, with `safePolygon`, any time the pointer rests between the two elements.

Upstream: not reported. Related by title: [#2463](https://github.com/floating-ui/floating-ui/issues/2463), closed, a popover appearing after the reference was removed.

Cause: [useHover.ts:477-489](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L477-L489). The effect has `elements.domReference` among its dependencies, so its cleanup runs whenever the reference changes, not only on unmount: `cleanupMouseMoveHandler()` unbinds the `mousemove` handler of `safePolygon`, and `clearTimeoutIfSet(timeoutRef)` drops the close timer. The new reference gets listeners from the effect at [:244](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L244-L426), but nothing starts the close again: the pointer already left, and a removed element gets no `mouseleave`.

Counterexample from `Hover` (C2, `NoStuckOpen`):

```
1. user: pointer enters the reference     onOpenChange(true, hover); the popover opens
2. user: pointer leaves, goes away        mouseleave: closeWithDelay starts the close timer (timeoutRef)
3. app: the reference is replaced         setReference(null), setReference(new element): domReference changes
4. effect cleanup of :477                 timeoutRef cleared; no timer, no handler
5. rest: open, pointer away, oe = hover   NoStuckOpen violated
```

With `safePolygon` (C1, C3, C4) the same with a handler in place of the timer: the pointer rests between the two (a `mousemove` that stays), the reference is replaced, the handler is unbound.

Repro: `npm test` (React 18 and 19, StrictMode off and on): `close delay, the reference is replaced` and `safePolygon, the reference is replaced` fail with `the pointer is away and the popover is still open`. The controls, the same steps without the replacement, pass.

Change checked in the model (`Fixed = TRUE`): the effect of :477 cleans up on unmount only (`[]`), and `cleanupMouseMoveHandler` also clears the polygon timer (bug 4). `NoStuckOpen` holds in C1 to C4. Not applied to the library: after a replacement the handler still has the old reference in its context, which the model does not show.

### 2. The timer of `delay.open` opens a popover that the app closed, with the pointer away

Severity: low. Narrow: the popover must be opened by something else (focus here) during the open delay, the pointer must leave while it is open, and the app must close it without going through `onOpenChange` before the delay ends. The popover then opens by itself, pointer away, and stays until the next hover or Escape.

Upstream: not reported.

Cause: [useHover.ts:266-270](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L266-L270) starts the timer on `mouseenter` whether or not the popover is open, and its only check is `!openRef.current` when it fires. `onReferenceMouseLeave` clears `timeoutRef` only `if (!open)` ([:289-292](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L289-L292)): a comment says why, the close timer of `onScrollMouseLeave` shares the ref. The `openchange` listener ([:153-169](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L153-L169)) clears it for closes that go through `onOpenChange`, not for `setOpen(false)` in the app.

Counterexample from `Hover` (C1, `NoStuckOpen`, third step onwards):

```
1. user: pointer enters the reference     open timer (delay.open) starts
2. user: focus on the reference           onOpenChange(true, focus): open
3. user: pointer leaves, in the gap       open: the timer is not cleared; handler bound
4. app: closes the popover itself         no 'openchange' event: timer kept; handler unbound by the layout effect
5. user: pointer goes away
6. timer fires                            openRef.current is false: onOpenChange(true, hover); opens, no handler, no timer
```

Repro: `npm test`: `open timer, the app closes it` fails with `opened by the timer of a hover that is over: [[true,"focus"],[true,"hover"]]`. The control closes it through the hook (blur) and stays closed.

Change checked in the model: the timer opens the popover only while the pointer is over the reference. `NoStuckOpen` holds in C1.

### 3. A pass over the reference that did not open the popover leaves a `mousemove` listener on the document

Severity: low. One listener, which does nothing: it was made while the floating element did not exist, and its context keeps that. It stays until the next `mouseleave` of the reference, or the unmount; each `mousemove` on the page calls it.

Upstream: not reported. Related by title: [#2118](https://github.com/floating-ui/floating-ui/pull/2118), closed, "use unbind ref to cleanup mousemove".

Cause: [useHover.ts:276-326](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L276-L326). With `handleClose`, `onReferenceMouseLeave` binds the handler whether or not the popover is open. The layout effect that unbinds it ([:468-475](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L468-L475)) runs when `open` changes to false, which never happens here.

Counterexample from `Hover` (C1, `NoHandlerWhenClosed`):

```
1. user: pointer enters the reference     open timer starts (delay.open)
2. user: pointer leaves before it fires   mouseleave, open = false: timer cleared, handler bound (hd)
3. rest: closed, handler on the document  NoHandlerWhenClosed violated
```

I also tried to turn it into a visible bug (a popover opened by focus, then a mouse move that closes it): it does not close, because the handler's context has no floating element. So this is a leak and not more.

Repro: `npm test`: `closed popover, pointer passes over the reference` fails with `1 mousemove listener on the document while closed`.

Change checked in the model: bind no handler for a leave while closed. `NoHandlerWhenClosed` holds in C1, C3, C4.

### 4. `safePolygon`'s 40 ms timer outlives its handler

Severity: low. 40 ms windows. 4a: `onOpenChange(false)` is called after the component unmounted (the app's callback runs; with state in a parent it sets state). 4b: a popover that closed and opened again within 40 ms is closed by the old timer with the pointer on the reference.

Upstream: not reported. Related by title: [#1705](https://github.com/floating-ui/floating-ui/issues/1705), closed, "Timeouts in onMouseMove and onMouseEnter not cleared on unmount", and the fix [#1707](https://github.com/floating-ui/floating-ui/pull/1707); it cleared the timers of `useHover`, not the one inside `safePolygon`.

Cause: the timer is a `timeoutRef` made by `safePolygon()` itself ([safePolygon.ts:394](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/safePolygon.ts#L394)); only the next call of its `onMouseMove` clears it ([:96-100](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/safePolygon.ts#L96-L100)). `cleanupMouseMoveHandler` ([useHover.ts:221-224](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useHover.ts#L221-L224)) unbinds the listener, so there is no next call, and neither the unmount effect nor the effect that runs when the popover closes reaches the timer. When it fires, `close()` calls `onClose`, which calls `closeWithDelay` and `onOpenChange(false)`. The timer starts at `mouseleave` itself (`onScrollMouseLeave`), so it exists as soon as the pointer leaves the reference inside the polygon.

Counterexample from `Hover` (C1; `NoCallbackAfterUnmount` for 4a, `NoCloseUnderPointer` for 4b):

```
4a. pointer enters (popover opens), leaves to the gap, a mousemove in the polygon: timer 'poly' set
    the component unmounts: cleanup of :477 clears timeoutRef and the handler, not the 'poly' timer
    timer fires: onOpenChange(false) with no component   late = 1
4b. same up to the timer; the app closes the popover; the pointer enters the reference: it opens again
    the old timer fires: onClose, closeWithDelay: onOpenChange(false, hover) with the pointer on the reference   bad = 1
```

Repro: `npm test`: `safePolygon timer, unmounted within 40 ms` fails with `onOpenChange was called after the unmount` (actual `[[false, 'safe-polygon']]`), and `safePolygon timer, timer pending when it closed, popover reopened` fails with `closed by the old timer, with the pointer on the reference: [[true,"hover"],[true,"hover"],[false,"hover"]]`. The controls pass: with the timer cleared by a `mousemove` that stays inside, or the component kept mounted, the callback is the one the timer is meant to make.

Change checked in the model: `cleanupMouseMoveHandler` also clears the polygon timer. `NoCallbackAfterUnmount`, `NoPolygonTimerWhenClosed` and `NoCloseUnderPointer` hold in C1, C3, C4.

### 5. Two blurs in one tick leave a timer of `useFocus` that survives the unmount

Severity: low. Narrow: focus, blur, focus and blur again before the first 0 ms timer runs, then an unmount in the same tick. The app's `onOpenChange(false, focus)` runs after the unmount.

Upstream: not reported.

Cause: [useFocus.ts:146-190](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useFocus.ts#L146-L190). Each `onBlur` assigns `timeoutRef.current = window.setTimeout(...)` without clearing the previous one, and the unmount effect ([:116-120](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react/src/hooks/useFocus.ts#L116-L120)) clears only the last.

Counterexample from `Hover` (C2, `NoCallbackAfterUnmount`): focus (opens), blur (timer 1), focus, blur (timer 2, `bt` = 2), the component unmounts (timer 2 cleared), timer 1 fires: `late = 1`.

Repro: `npm test`: `useFocus blur timer, two blurs, unmounted` fails with `onOpenChange was called after the unmount`, actual `[[false, 'focus']]`. The control, one blur, passes.

Change checked in the model: `onBlur` clears the previous timer. `NoCallbackAfterUnmount` holds in C2.

### 6. With an async `platform`, `useFloating` can show the position of the reference that was replaced

Severity: low. Needs a custom `platform` whose measurement is asynchronous and takes a different time for two calls; with `@floating-ui/dom`'s own platform every step is a microtask and the results come in the order of the calls. The floating element stays at the old reference's place until the next `autoUpdate` event (a scroll, a resize).

Upstream: not reported.

Cause: [useFloating.ts:80-113](https://github.com/floating-ui/floating-ui/blob/12d94738472e922e1b3fa31b02b2b61b9ed77e6a/packages/react-dom/src/useFloating.ts#L80-L113). `update()` reads `referenceRef.current` and `floatingRef.current` when called, and the `.then` writes `data` for whatever resolved, if the hook is mounted and the data differ. It does not ask whether the elements it measured are still the ones in the refs.

Counterexample from `Position` (`Async = TRUE`, `PositionIsCurrent`):

```
1. mount, open: the floating element is on screen; autoUpdate calls update(): measures (ref 1, flt 1)
2. app: the reference is replaced (ref 2); the effect subscribes again and calls update(): measures (ref 2, flt 1)
3. the measurement of (ref 2, flt 1) resolves; data = (2, 1)
4. the measurement of (ref 1, flt 1) resolves; data = (1, 1)
5. rest, nothing in flight: the position is that of the reference that is gone
```

Repro: `npm test`: `position after the reference was replaced, answers out of order` fails with `positioned for the reference that was removed: translate(125px, 120px)` (the new reference is at x = 300, so 325 is right). The control, answers in order, passes.

Change checked in the model: a result is written only for elements that are still subscribed. `PositionIsCurrent` holds with `Async = TRUE`.

## Checked, no bug

* `Position.tla`, with the platform of `@floating-ui/dom` (`Async = FALSE`): `PositionIsCurrent`, `SubscribedToWhatIsOnScreen` and `ClosedIsNotPositioned` hold, with up to 5 clicks, swaps and pokes (4 in the CI run), React 18 and 19, StrictMode on and off. The last two hold also with `Async = TRUE`. `run.sh` breaks the model on purpose (no cleanup of the subscription, no reset of `isPositioned`) to see that each invariant can fail.
* `FloatingPortal` and `useFloatingPortalNode`: read, not modelled. Tested directly (`repro.test.mjs`): a new `root` moves the node and the unmount leaves nothing in the DOM, on React 18.3.1 and 19.3.1, StrictMode on and off.
* `CloseMeansOpen` is violated in every setup but C4 with the changes: `onOpenChange(false)` is called while the popover is closed (a blur after Escape, a pass over the reference with `delay.close`). I read it as the design, a callback that reports the intent, and did not count it.
* The `openchange` emitter, `blockFocusRef` and `blockMouseMoveRef` kept the invariants in all setups.

## Not modelled

* `restMs`, `mouseOnly`, touch and pen, `blockPointerEvents`, `useClick`, the window `blur` listener of `useFocus`, `:focus-visible`, scroll and outside-press dismissal of `useDismiss`, `FloatingFocusManager`, `FloatingTree` (read: its nodes are added and removed in a layout effect and `getNodeChildren` reads `context.open` of the last commit; nothing was checked), `useInteractions`, the `useId` fallback.
* The geometry of `safePolygon`: a point is on the reference, on the floating element, in the gap (stay or wait) or away. Whether a real path through the polygon reaches the "wait" outcome is taken from the code; the repro tests use points that I computed from its rectangles in jsdom.
* `useEffectEvent` and `useLatestRef` are taken to hold the latest committed value. The timers that call them run only when React is idle, when the refs of both have been written (`InsertionEffect` models the difference between the two inside a commit, [#130](https://github.com/soasme/React.tla/issues/130)). The world holds refs and listeners by hand ([#127](https://github.com/soasme/React.tla/issues/127), [#126](https://github.com/soasme/React.tla/issues/126)), and the pointer and focus transitions are written in the model ([#131](https://github.com/soasme/React.tla/issues/131)). `ReactDOM.flushSync` in the `.then` of `useFloating` is taken as a plain state update ([#59](https://github.com/soasme/React.tla/issues/59)).
* In `Position.tla`: the middleware and `deepEqual`, the strategy and the values of x and y, elements given through the `elements` option, the animation frame loop of `autoUpdate`, and each source of its updates (one poke stands for all). In `Hover.tla`: user steps happen only when React is idle, so an event between a commit and its passive effects is not explored.

## Rerun

```sh
cd examples/floating-ui
manyan -add https://github.com/soasme/React.tla
./run.sh                               # every invariant, four setups, as is and with the changes
manyan -noGenerateSpecTE Hover.tla     # NoStuckOpen violated (exit 12); HoverFixed.tla: no error
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

Gaps in React.tla hit while modelling this are filed as [#130](https://github.com/soasme/React.tla/issues/130) (an insertion effect, for `useEffectEvent` as the library writes it; now `InsertionEffect`) and [#131](https://github.com/soasme/React.tla/issues/131) (pointer and focus transitions for `Env`).

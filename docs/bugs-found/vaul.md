# vaul 1.1.2

Project: [emilkowalski/vaul](https://github.com/emilkowalski/vaul), version 1.1.2, commit [`73d06cd`](https://github.com/emilkowalski/vaul/tree/73d06cdd3fd990bf4b83214cfe240c246908af0d), MIT license. Checked with React.tla 0.2.0 and Manyan 0.38.0, under React 18 and 19, StrictMode on and off.

Files: [examples/vaul](../../examples/vaul).

## What the model covers

`DrawerRoot.tla` models `Drawer.Root` and `Drawer.NestedRoot` with the Radix Dialog under them as two user actions, `trigger` (Radix calls `onOpenChange(true)`) and `dismiss` (Escape, overlay, `Drawer.Close`: `onOpenChange(false)`):

* `useControllableState` ([src/use-controllable-state.ts](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-controllable-state.ts)): its three ways to change `isOpen`. Uncontrolled, `onChange` runs in an effect when the value differs from the last one. Controlled, `setValue` calls it at once. Controlled, when the page changes the `open` prop, nothing calls it.
* `onChange` of `Root` ([src/index.tsx:173](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L173-L199)): `onOpenChange`, `restorePositionSetting()`, and the `onAnimationEnd` timer.
* `closeDrawer(true)` ([src/index.tsx:536](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L536-L549)): `onClose` and the timer that sets the active snap point back to the first one.
* `usePositionFixed` ([src/use-position-fixed.ts](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-position-fixed.ts)): its effect, the cleanup on unmount, and the module-level `previousBodyPosition` that every drawer shares. `hasBeenOpened` is set only by the Radix handler. The browser is taken to be Safari, the only one where this code does anything.
* The parent of a `NestedRoot`: `onNestedOpenChange(true)` scales it, and the `onClose` of `closeDrawer` restores it.
* The page: it holds `open` for one or two drawers and passes it as a prop (controlled) or not, can set it itself, and can hide and show the drawers.

`Drawers = 2` renders two sibling drawers, `Nested = TRUE` makes the drawer a nested one, `Controlled` selects the prop, `Fixed = TRUE` applies the change described under each bug.

## Invariants

| Invariant | Says | Why |
|---|---|---|
| `EveryCloseAnnounced` | at rest, every close that was committed was seen by `onChange` | `onAnimationEnd` is documented as "triggered after the open or close animation ends" ([DialogProps](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L98-L102)) |
| `LockedWhileOpen` | at rest, while a drawer is open, the body is locked | the point of `usePositionFixed` |
| `UnlockedWhenClosed` | at rest, with no drawer open, the body is not left locked | the same |
| `ParentRestored`, `ParentScaled` | at rest, a nested drawer's parent is scaled exactly while it is open | the stacking effect of nested drawers |
| `NoResetWhileOpen` | the snap point timer of a close never resets a drawer that is open again | the timer is meant for the exit animation |
| `NoCallbackAfterUnmount` | no timer calls the page after the drawer unmounted | |

Six confirmed bugs. I confirmed each in real React 18.3.1 and 19.3.1, in jsdom, with vaul 1.1.2 from npm, with and without StrictMode. Controls, the same scenario by the path the code handles, pass.

| # | Bug | Severity | Upstream |
|---|---|---|---|
| 1 | `onAnimationEnd` is not called when the page changes `open` | medium | open issue [#520](https://github.com/emilkowalski/vaul/issues/520) (the opening case) |
| 2 | A drawer opened by `open` or `defaultOpen` never locks the body | medium | not reported |
| 3 | A nested drawer opened, closed or unmounted from outside leaves its parent in the wrong scale | medium | open issue [#540](https://github.com/emilkowalski/vaul/issues/540) for opening; closing and unmounting not reported |
| 4 | The close timer resets the snap point of a drawer that was opened again | low | not reported |
| 5 | The close timers call the page's callbacks after the drawer unmounted | low | not reported |
| 6 | Closing one drawer unlocks the body while another is open | low | open issue [#397](https://github.com/emilkowalski/vaul/issues/397) (same symptom, no cause given) |

## Bugs

### 1. `onAnimationEnd` is not called when the page changes `open`

Severity: medium. A page that resets its state in `onAnimationEnd` (the prop's own use case: "Useful to revert any state changes") is never told, when it closes the drawer itself, for example after a submit. The controlled `open` prop is the documented way to do that.

Upstream: [#520](https://github.com/emilkowalski/vaul/issues/520), open, reports it for opening. I found nothing for closing. Related: [#558](https://github.com/emilkowalski/vaul/issues/558).

Cause: [src/use-controllable-state.ts:47](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-controllable-state.ts#L47-L54). Controlled, only `setValue` calls `handleChange`, and only the Radix handler calls `setValue`. When the page sets `open`, `onChange` of `Root` ([src/index.tsx:173](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L173-L199)) does not run, and it is where the `onAnimationEnd` timer starts. The uncontrolled path has an effect for this ([line 27](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-controllable-state.ts#L27-L35)); the controlled one has none.

Counterexample from `DrawerRoot` with `Controlled = TRUE`, `EveryCloseAnnounced`:

```
1. page: appOpenA              open = TRUE (prop)
2. render, commit              drawer open, no onChange, no timer
3. page: appCloseA             open = FALSE
4. render, commit              closeCommitted = 1, closeNotified = 0, tasks = <<>>
```

Repro: `npm test` (React 18 and 19): `onAnimationEnd after close, closed by the open prop` fails with `onAnimationEnd calls: [true]`. The control, closed by Escape, passes. (`true` is from the opening through the trigger.)

Model check of the fix: `onChange` runs in an effect for every change of `isOpen`, controlled or not. `EveryCloseAnnounced` then holds.

### 2. A drawer opened by `open` or `defaultOpen` never locks the body

Severity: medium. Safari only. The page behind the drawer scrolls and the Safari toolbar behaviour that `usePositionFixed` exists for comes back. Any drawer that is open without a `Drawer.Trigger` click is affected: the `open` prop set by the page, or `defaultOpen`.

Upstream: not reported.

Cause: [src/index.tsx:754](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L750-L760) sets `hasBeenOpened` only in the handler that Radix calls. [src/use-position-fixed.ts:127](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-position-fixed.ts#L127) returns while it is false, so `setPositionFixed` never runs. The same flag disables `usePreventScroll` ([src/index.tsx:246](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L245-L247)), the iOS lock; I did not run that one, as it needs an iOS platform.

Counterexample, `Controlled = TRUE`, `LockedWhileOpen`:

```
1. page: appOpenA              open = TRUE, been = FALSE
2. render, commit              world.open = {A}
   passive effects             "pos" returns at once: locked = FALSE
```

Repro: `body position lock while open, opened by the open prop` and `... opened by defaultOpen` fail with `body.style.position is ""`. The control, opened by `Drawer.Trigger`, has `position: fixed`.

Model check of the fix: `been` counts as true while the drawer is open. `LockedWhileOpen` then holds for one and two drawers.

### 3. A nested drawer opened, closed or unmounted from outside leaves its parent in the wrong scale

Severity: medium. The parent drawer stays scaled to `(width - 16) / width` and shifted up 16 px after the nested one is gone, for good, or does not scale when the nested one opens.

Upstream: [#540](https://github.com/emilkowalski/vaul/issues/540) (open) is the opening case, with controlled drawers. The closing and the unmounting are not reported.

Cause: `NestedRoot` ([src/index.tsx:1100](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L1100-L1130)) restores the parent in `onClose`, which only `closeDrawer` calls, and scales it in `onOpenChange(true)`, which only `onChange` calls. Both are the paths of bug 1: the Radix handler, or an uncontrolled change. A page that sets the nested `open` prop skips both. A nested drawer that unmounts while open has no cleanup at all.

Counterexample, `Controlled = TRUE`, `Nested = TRUE`, `ParentRestored`:

```
1. user: trigger               Radix onOpenChange(true): onNestedOpenChange(true): scaled = TRUE
2. page: appCloseA             open = FALSE (prop)
3. render, commit              nested closed, scaled = TRUE
```

With `Controlled = FALSE`, `Nested = TRUE`, `ParentRestored` is also violated, by `hide` while the nested drawer is open. `ParentScaled` is violated by `appOpenA`.

Repro: `parent after the nested drawer closes, closed by the open prop` fails with `parent transform after the nested drawer closed: scale(0.984375) translate3d(0, -16px, 0)`. `parent after the nested drawer unmounted while open` fails the same way. `parent while the nested drawer is open, opened by the open prop` fails with an empty transform. The controls, Escape and `Drawer.Trigger`, pass.

Model check of the fix: the nested drawer scales its parent in an effect, and restores it in that effect's cleanup. `ParentRestored` and `ParentScaled` hold for both setups.

### 4. The close timer resets the snap point of a drawer that was opened again

Severity: low. The window is 500 ms: close, open again inside it, and the drawer jumps from the snap point the user chose to the first one, while it is open and may be under the finger.

Upstream: not reported.

Cause: [src/index.tsx:544](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L544-L548). `closeDrawer` starts `setTimeout(() => setActiveSnapPoint(snapPoints[0]), 500)`. Nothing clears it, and it does not look at whether the drawer is open.

Counterexample, `Controlled = FALSE`, `NoResetWhileOpen`:

```
1. user: trigger          open
2. user: dismiss          closeDrawer(true): timer "snap" started, closed
3. user: trigger          open again
4. timer "snap" fires     setActiveSnapPoint(snapPoints[0]) while open
```

Repro: `snap point is not reset while the drawer was reopened` fails with `snap point set while the drawer was open: [{"s":0.5,"open":true}]`.

Model check of the fix: the timer does nothing for a drawer that is open. With it, `NoResetWhileOpen` holds.

### 5. The close timers call the page's callbacks after the drawer unmounted

Severity: low. `onAnimationEnd(true | false)` and `setActiveSnapPoint(snapPoints[0])` reach the page up to 500 ms after the drawer is gone. React 18 and 19 do not warn about a state update on an unmounted component, so the effect is a stale callback that sets state of a page that moved on, for example a route change that unmounts the drawer right after it closed.

Upstream: not reported.

Cause: the timers of [src/index.tsx:180](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L180-L182) and [src/index.tsx:544](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/index.tsx#L544-L548) are not stored and not cleared when `Root` unmounts. (`nestedOpenChangeTimer` is stored, and only the next call clears it.)

Counterexample, `NoCallbackAfterUnmount`:

```
1. user: trigger                  open, task animEnd(TRUE) started
2. page: hide                      drawer unmounted, mounted = {}
3. the timer fires                 late = TRUE
```

Repro: `no app callback after the drawer unmounted` fails with `after unmount: onAnimationEnd(true), onAnimationEnd(false)`.

Model check of the fix: the cleanup of the drawer cancels its timers. With it, `NoCallbackAfterUnmount` holds. The model needs every task named (see gap issue 94 below).

### 6. Closing one drawer unlocks the body while another is open

Severity: low. Safari only, and it needs two drawers open at the same time that are not nested, such as one opened from a button inside the other. After the first closes, the page behind the second scrolls.

Upstream: [#397](https://github.com/emilkowalski/vaul/issues/397), open, reports "when I jump between multiple drawers on the same level ... the body styles, especially the `position: fixed` are not added". It names no cause.

Cause: `previousBodyPosition` is a module variable shared by all drawers ([src/use-position-fixed.ts:8](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-position-fixed.ts#L8)). The first drawer to open fills it, and the second skips `setPositionFixed` because it is not `null`. When the first closes, [line 140](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-position-fixed.ts#L127-L142) calls `restorePositionSetting()` without asking whether another drawer is open; only the unmount cleanup ([line 119](https://github.com/emilkowalski/vaul/blob/73d06cdd3fd990bf4b83214cfe240c246908af0d/src/use-position-fixed.ts#L113-L123)) does. The second drawer then never locks, because its effect has already run.

Counterexample, `Drawers = 2`, `LockedWhileOpen`:

```
1. user: trigger A         locked = TRUE (A saved the body position)
2. user: trigger B         B skips setPositionFixed
3. user: dismiss A         restorePositionSetting(): locked = FALSE
4. render, commit          world.open = {B}, locked = FALSE
```

Repro: `body position lock with two drawers, A closes while B is open` fails with `body.style.position` equal to `""`. The control, B closes before A, passes.

Model check of the fix: the position is restored only when no other drawer is open. With it, `LockedWhileOpen` and `UnlockedWhenClosed` hold.

## Not modelled

* Dragging and release: `onPress`, `onDrag`, `onRelease`, `shouldDrag`, velocity, `justReleased`, and the pointer events of `Content`. The drag handlers read refs and the DOM transform, which React.tla cannot model. They are not covered, so I make no claim about fast pointer events.
* Snap points: `useSnapPoints` itself, `snapToPoint`, the dimensions. The model has only the timer that calls `setActiveSnapPoint`.
* `usePreventScroll` (iOS only), `useScaleBackground`, `modal = false`, `noBodyStyles`, `preventScrollRestoration`, the keyboard handling with `visualViewport`, and the `Handle`'s timers.
* The exit animation of Radix's `Presence`. The model closes at once. Radix's own scroll lock (`RemoveScroll`), which [vaul issue 656](https://github.com/emilkowalski/vaul/issues/656) is about, is Radix code and not modelled.
* The DOM: the parent's transform is a boolean `scaled`, and the body lock a boolean `locked`. Real time: a timer fires at any point after it starts, so 500 ms is not a number.
* The `Fixed` model is the smallest change I could think of for each bug, not a patch for the project.

A check that holds means no counterexample within these limits (3 mounts, 4 tasks, 6 user actions), not that the library is correct.

## Method

1. Read the 2,300 lines of `src/`, pick the code that has timers, effects, module state and callbacks, and write down what must hold.
2. Model it, then check on React 18 and 19, StrictMode on and off.
3. Reproduce every counterexample with vaul 1.1.2 from npm. I did it before writing the page; each of the six reproduced, so no violation was a model mistake that survived.
4. Change the model the way a fix would, and check that the invariant holds.

Errors in my own model on the way, all fixed before the page: a handler of an old render stayed enabled after the action limit, which made the state space infinite; an unmount while open, remounted, looked like a close that was never announced; a first fix for bug 3 cleared the scale in a cleanup that StrictMode runs once at mount, and the fixed model failed under StrictMode only; `ParentRestored` and `LockedWhileOpen` are not meaningful for a non-nested or a nested drawer respectively and are guarded.

## Gaps in React.tla found on the way

* [#76](https://github.com/soasme/React.tla/issues/76) (existing): a child cannot call a `setState` its parent passed. The model builds the parent's `self` by hand from `tree`.
* [#94](https://github.com/soasme/React.tla/issues/94) (new): `Cancel` needs every `Task(name, arg)` written out.
* [#75](https://github.com/soasme/React.tla/issues/75) (existing): timers of one delay fire in order. The model lets every timer fire at any time, which is more than the browser does but does not change these six bugs, because each needs only an order the browser allows.

## Checks

196 model runs: 49 checks of an invariant on a setup (uncontrolled, controlled, two drawers, nested, nested and controlled; as the library is and with the fix), each on React 18 and 19 with StrictMode on and off. They took about 4 minutes on 4 cores. The largest holding run (two drawers, fixed) has 14,589 distinct states. A violated run stops at the first counterexample. 56 real-React runs (28 tests, React 18.3.1 and 19.3.1).

## Reproduce

In `examples/vaul`:

```sh
manyan -add https://github.com/soasme/React.tla
./run.sh                                            # the models
npm install && for v in 18 19; do npm run react:$v && npm test; done
```

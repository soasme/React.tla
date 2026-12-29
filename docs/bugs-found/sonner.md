# sonner 2.0.8

**Project:** [emilkowalski/sonner](https://github.com/emilkowalski/sonner), package `sonner`
2.0.8 (the latest release), tag `v2.0.8`, commit
`6739aca5f668a33a4fd1d2fd9f758dff95c57466`. Read-only clone; the model quotes no
project code beyond one-line comments with the source line.
**Checked with:** Manyan 0.38.0 and TLC 1.8.0 (CI runs both), React.tla 0.2.0, real
React 18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 6 bugs (4 medium, 2 low), all reproduced in real React on the published
`sonner@2.0.8`, in 8 repro tests: 3 ways a `toast(id)` call is lost (1 to 3), a stack that
stays open and keeps every timer paused (4), a press that pauses the timers for good (5), and
a layout flaw (6). Three are described by upstream issues or pull requests (2, 3, 5); three are
not reported (1, 4, 6). Bugs 2 and 3, and 1 as a side effect, are fixed on the project's `main` by a
commit that is not in a release (2.0.8 is the latest).

Everything is in [`examples/sonner/`](../../examples/sonner).

## What was modelled

Sources: `src/state.ts` (367 lines, `Observer`: `create`, `dismiss`, `subscribe`,
`publish`) and the parts of `src/index.tsx` (855 lines) that hold the toast
lifecycle: `<Toast>` (heights, timer and delete effects, `deleteToast`), `<Toaster>`
(`removeToast`, the subscribe effect, the `[toasts]` effect, the hotkey, hover, press
and release handlers), about 650 lines in all.

| in sonner | in `Sonner.tla` |
|---|---|
| `ToastState`: `toasts`, `dismissedToasts`, `pendingDismissals`, `create` (update or add, cancel a pending dismissal), `dismiss(id)` with its `requestAnimationFrame`, `dismiss()` of all, `subscribe` with its replay | the world: the store's fields, a version number for each toast |
| the subscriber's `setTimeout(0)` + `flushSync`, and the Toaster's own `requestAnimationFrame` after a dismissal | tasks `pub` (in order, one queue), `srAF` (the store's frame), `draf` (the Toaster's frame) |
| `<Toaster>` state `toasts`, `heights`, `expanded`, `interacting`; effects `subscribe` and `[toasts]` | the state of the `Toaster` component |
| `<Toast>` per id: `mounted`, `removed`; effects in hook order: mount, heights, layout, timer, delete; `deleteToast`; the 200 ms exit; the auto-close timer | the `Toast` component, keyed by id; tasks `exit` and `auto` |
| `removeToast`'s updater that calls `ToastState.dismiss` | run at the call, from a mirror of the Toaster's list in the world ([#74](https://github.com/soasme/React.tla/issues/74)) |
| the user: hover, press and release, the hotkey, a blur, the close button | events of the `Toaster` and `Toast` |

**Not modelled:** promise toasts (`toast.promise`), the length of every delay, including
how much time a hover leaves a toast (React.tla has no clock, [#38](https://github.com/soasme/React.tla/issues/38)),
swipe, `useSonner()`, `toasterId`, positions, the document being hidden
(`useIsDocumentHidden`, which needs `InitState` to read the world, [#37](https://github.com/soasme/React.tla/issues/37)),
the numbers of the heights (the model keeps a set of ids), the theme, the other props
of a toast. A `flushSync` is a task whose render is done before the next task (not
`flushSync` itself, [#59](https://github.com/soasme/React.tla/issues/59)).

Gaps in React.tla met on the way, all new: [#74](https://github.com/soasme/React.tla/issues/74)
(an updater with a side effect), [#75](https://github.com/soasme/React.tla/issues/75) (timers of
one delay fire in order; a timer waits for React), [#76](https://github.com/soasme/React.tla/issues/76)
(a child calls its parent's setter). Existing: [#37](https://github.com/soasme/React.tla/issues/37),
[#38](https://github.com/soasme/React.tla/issues/38), [#59](https://github.com/soasme/React.tla/issues/59).

### Choices that cut what the model can do

* Tasks do not overtake React: a timer or a frame callback fires only when React has no
  render or effect left (`ACTION_CONSTRAINT TasksWait`). Without it, a 4 s timer fires between a
  commit and its passive effects, and the checker reports bugs that need that.
* A frame callback does not overtake a `setTimeout(0)` that is due (`FramesWait`). Without it,
  a toast published by a 0 ms timer arrives after two animation frames, which a browser
  does not do.
* `FrameGap = TRUE` makes the Toaster's `requestAnimationFrame` after `dismiss(id)` a frame
  after the store's. `FALSE` makes them one step, which is how bugs 2 to 4 are isolated from bug 1.
* The close button is offered after the toast has mounted; a click between the commit and the
  passive effects is not.

## Invariants

| invariant | in React terms |
|---|---|
| `LastCallWins` | when the store, the Toaster and the toasts have settled, after `toast(id)` the toast with that id is on screen with the text of the call (unless it closed by itself or by its button since); after `toast.dismiss(id)` it is not |
| `StoreMatchesScreen` | at rest, `toast.getToasts()` is the toasts on screen |
| `HeightsMatchToasts` | at rest, a toast that is shown has a place in the stack's `heights`, and a toast that is gone has none |
| `ExitingGivesUpItsHeight` | a toast that is leaving has no place in `heights`, so the others close the gap |
| `TimerRunsWhenIdle` | when no pointer is over the toasts, none has focus, and none is held, a toast with a duration has its timer running |
| `NotHeldOpenByNobody` | when no pointer is over the toasts and none has focus, the stack is not expanded |
| `NotInteractingAfterRelease` | once the pointer is released, the Toaster is not interacting |

All are checked at rest (`Quiescent`); the first three also wait until no publication, frame
callback or exit timeout of the store is in flight (`Settled`). Each invariant was shown able to fail:
six fail on the real bugs below, `HeightsMatchToasts` also fails when the effects that add a
toast's height are removed from the model, and `TimerRunsWhenIdle` also fails when the timer
effect no longer starts the timer.

## Bugs

Counterexamples are from Manyan; the steps are what the app, the user, the timers and
React do, in order. Each scenario is a line of `examples/sonner/scenarios.sh`. All four
combinations of React 18 or 19 and StrictMode on or off give the same result for each
check below. The repro tests are in `examples/sonner/repro/repro.test.mjs`; the output is
from `REPRO_DIR=react-19.3.1 node --test repro.test.mjs`, and React 18.3.1 gives the same, with
and without `STRICT=1`.

### 1. `toast(id)` right after a dismissal is removed by the dismissal's last frame · low

*Invariants:* `LastCallWins` and `StoreMatchesScreen`. *Scenarios:* `frames`, `dismissall`.
*Source:* `state.ts` `dismiss` (lines 142 to 168) and `index.tsx:671` (the Toaster's own
`requestAnimationFrame`).

Steps (19 states), `toast.dismiss('x')`: the store schedules a frame; the frame runs and tells the Toaster, which
schedules a second frame to set `delete: true` on the toast with that id. The app calls
`toast('two', { id: 'x' })` between the two frames. `create` finds no pending dismissal
(the first frame cleared it) and publishes the toast; the Toaster adds it, and then the second
frame sets `delete: true` on it. The toast is on screen for 200 ms and leaves.

Steps, `toast.dismiss()` of all: the store hands `{ id, dismiss: true }` to the Toaster, which
schedules its frame. `toast('two', { id: 'x' })` in the same frame has the same result.

Repro: `1a` drives the two frames by hand; `1b` calls `toast.dismiss()` and then `toast('two', { id: 'x' })`
and waits.

```
not ok 1 - 1a. toast(id) between the two frames of a dismissal is shown
  + actual - expected   + []   - [ 'two' ]
not ok 2 - 1b. toast(id) right after toast.dismiss() is shown
  + actual - expected   + []   - [ 'two' ]
```

Severity: low. The window is one animation frame (16 ms) after `dismiss(id)`, and the frame of
`dismiss()` for every toast. An app that dismisses and shows a toast of one id in a row
(a "replace the toast" button) hits the second case.

Upstream: not reported as such. The Toaster's second frame is gone on `main` (#825, below): the unreleased
commit [`0d32cb4`](https://github.com/emilkowalski/sonner/commit/0d32cb4) hands dismissals over in one step.

### 2. `toast(id)` while a dismissed toast with that id leaves is removed with it · medium

*Invariant:* `LastCallWins`. *Scenario:* `dismiss`. *Source:* `index.tsx:672`
(`{ ...t, delete: true }`), `index.tsx:678-694` (the merge of a published toast into the one
that is there), `index.tsx:192-201` (`deleteToast`'s `setTimeout(removeToast, 200)`).

Steps (25 states): `toast('one', { id: 'x' })`; `toast.dismiss('x')`; the frames run and the
Toaster marks the toast `delete: true`; the toast starts leaving (`removed`, a 200 ms timeout).
The app calls `toast('two', { id: 'x' })`: the store sees a dismissed id and treats it as a new
toast, and publishes it. The Toaster merges it into the entry that is there, `{ ...old, ...new }`,
which still has `delete: true`; the toast gets the new text and the delete effect runs again,
with a second timeout. The first timeout fires and `removeToast` removes the id; the second
finds no entry, so `removeToast` dismisses the id in the store. The text of the last call
is on screen for the rest of the 200 ms, and then neither the screen nor
`toast.getToasts()` has it.

Repro: `toast('one', { id: 'x' })`, `toast.dismiss('x')`, wait until `data-removed="true"`, then
`toast('two', { id: 'x' })`.

```
not ok 3 - 2. toast(id) while a dismissed toast with that id animates out is shown
  + actual - expected   + []   - [ 'two' ]
```

Severity: medium. A lost update with a 200 ms window, in an app that reuses one id for a
status toast. Nothing is shown, and no error.

Upstream: reported and fixed on `main`, not released. Issue
[#816](https://github.com/emilkowalski/sonner/issues/816) (closed; table of the cases, including
`toast.dismiss(id)`) and [#730](https://github.com/emilkowalski/sonner/issues/730) (closed) describe it;
pull request [#825](https://github.com/emilkowalski/sonner/pull/825) (merged 2026-12-21, after 2.0.8)
fixes #816 and #730 by marking the toast dismissed when its exit starts and giving a replacement its
own React key. Open pull requests with the same aim: [#794](https://github.com/emilkowalski/sonner/pull/794),
[#817](https://github.com/emilkowalski/sonner/pull/817), [#822](https://github.com/emilkowalski/sonner/pull/822).

### 3. `toast(id)` while a toast with that id closes by itself or by its button is removed with it · medium

*Invariant:* `LastCallWins`. *Scenarios:* `auto`, `close`. *Source:* `index.tsx:228-231` (the timer
calls `deleteToast`), `index.tsx:434-440` (the close button), `index.tsx:192-201`, `index.tsx:657-665`
(`removeToast`).

Steps (22 states, close button; the auto-close timer is the same in 22): `toast('one', { id: 'x' })`; the user clicks the close button;
`deleteToast` sets `removed` and starts the 200 ms timeout, and the store is not told (it is
told when the timeout calls `removeToast`). The app calls `toast('two', { id: 'x' })`: the store finds the
toast, so this is an update, which is published and merged; the toast shows the new text while
`removed` is still `true`. The timeout fires: the entry has no `delete` flag, so `removeToast`
calls `ToastState.dismiss('x')` and removes the toast. The last call was `toast`, and the id is
dismissed and not on screen. With the auto-close timer in place of the button, the same.

Repro: a toast with a 300 ms duration; wait until `data-removed="true"`; `toast('two', { id: 'x' })`.

```
not ok 4 - 3. toast(id) while an auto-closing toast with that id animates out is shown
  + actual - expected   + []   - [ 'two' ]
```

Severity: medium. A status toast that is updated just after its duration ends (a poll
that finishes late) shows its new text for 0 ms, and `toast.getToasts()` then says it is
dismissed.

Upstream: reported, fixed on `main`, not released. [#816](https://github.com/emilkowalski/sonner/issues/816)
describes exactly the auto-close case, and #825 fixes it (see 2). The closed pull request
[#788](https://github.com/emilkowalski/sonner/pull/788) (not merged) took another way for auto-close
only.

### 4. After the hotkey and a blur, the stack stays expanded and no toast closes · medium

*Invariants:* `NotHeldOpenByNobody`, `TimerRunsWhenIdle`. *Scenario:* `hotkey`.
*Source:* `index.tsx:751-770` (the keydown handler), `index.tsx:841-848` (hover), `index.tsx:821-829` (`onBlur`).

Steps (12 states): `toast('one')` (a toast with the default duration); the toast is shown and its timer starts; the user presses
Alt+T: the handler calls `setExpanded(true)` and focuses the list; the timer's effect depends on
`expanded`, so its cleanup clears the timer and nothing restarts it. The user moves focus
elsewhere. Nothing sets `expanded` back: `onBlur` only gives focus back, the `[toasts]` effect
runs when `toasts` changes and not on a blur, and `onMouseLeave` needs the pointer to have
entered. The toast stays on screen for good.

Repro: two toasts with a 300 ms duration; dispatch `keydown` with `altKey` and `code: 'KeyT'`;
`document.activeElement.blur()`; wait 1.2 s.

```
not ok 5 - 4. after the hotkey and a blur, toasts close by themselves
  + actual - expected   + [ 'two', 'one' ]   - []
```

Severity: medium. The user pressed a documented shortcut and moved on; every toast of the page
stays until a hover or Escape inside the list. A keyboard user who opens the stack and tabs
away meets it.

Upstream: not reported. Searched issues and pull requests for the hotkey, "expanded", keyboard and
focus. The nearest, [#823](https://github.com/emilkowalski/sonner/pull/823) ("pause toast timer
on focus and reset it on same-id updates", open), changes what focus does to the timer, not
what a blur does to `expanded`. The handler on `main` is the same.

### 5. A press that ends while its toast leaves pauses every later toast's timer for good · medium

*Invariant:* `NotInteractingAfterRelease`. *Scenario:* `press`, `hotkey`.
*Source:* `index.tsx:850-857` (`setInteracting(true)` on `pointerdown` and `false` on `pointerup`, on the `<ol>`).

Steps (20 states): `toast('one', { id: 'x' })`; `toast.dismiss('x')`; the toast starts leaving
(200 ms); the user presses on it (`interacting` becomes `true`); the toast is removed, the last one,
and the `<ol>` is no longer rendered. The user releases: no element hears the `pointerup`.
`interacting` stays `true`, and every toast shown later has its timer paused, as it is while
`interacting`. The press may also start before the dismissal, which is the second repro.

Repro `5a`: dismiss, wait for `data-removed="true"`, `pointerdown` on the toast, wait for it to go,
`pointerup` on the document, `toast('two')` with a 300 ms duration, wait 1.2 s. `5b`: `pointerdown`,
then `toast.dismiss('x')`, then the same.

```
not ok 6 - 5a. after a press on a toast that is leaving, later toasts close by themselves
  + actual - expected   + [ 'two' ]   - []
not ok 7 - 5b. after a press that ends because the toast was dismissed, later toasts close by themselves
  + actual - expected   + [ 'two' ]   - []
```

Severity: medium. A toast that never closes, for the rest of the session of the page, after
a press that is released as the toast goes.

Upstream: reported. Issue [#808](https://github.com/emilkowalski/sonner/issues/808) (open) lists four
ways to end a press outside the toaster, "the toast unmounts mid-press" among them. Open pull
requests: [#811](https://github.com/emilkowalski/sonner/pull/811) (clear on a press that ends outside),
[#775](https://github.com/emilkowalski/sonner/pull/775) and [#784](https://github.com/emilkowalski/sonner/pull/784)
(`pointercancel` only).

### 6. Updating a toast that is leaving gives its place in the stack back · low

*Invariant:* `ExitingGivesUpItsHeight`. *Scenarios:* `auto`, `close`. *Source:* `index.tsx:171-190`
(the layout effect re-adds a missing height when `toast.title` changes), `index.tsx:196`
(`deleteToast` removes it).

Steps (15 states, close button; 16 with the auto-close timer): a toast with a height in `heights` is leaving (`removed`; `deleteToast`
took the height away, so the toasts behind it have moved up). The app updates it with
`toast('two', { id: 'x' })`; the layout effect on `[mounted, toast.title, ...]` runs and adds
the height again. The toasts behind it move down again, for the rest of the 200 ms, and then
up when the toast is removed.

Repro: two toasts, the front one with a close button; click it; update it; read the other toast's
`--offset`.

```
not ok 8 - 6. a toast that leaves keeps no place in the stack when it is updated
  '14px' !== '0px'
```

Severity: low. Cosmetic and 200 ms; it comes with bug 3 and goes with it.

Upstream: not reported. Not checked against `main`: its exit path is different.

## No bug found

Under the bounds of `scenarios.sh`, all four combinations: `HeightsMatchToasts` holds in
`frames`, `dismissall`, `dismiss`, `auto` and `close`; `StoreMatchesScreen` holds in `dismiss`, `auto` and
`close` (it fails in `frames` and `dismissall`, bug 1); `TimerRunsWhenIdle` holds in `frames`, `dismissall`, `dismiss`, `auto` and `close`. `SonnerHolds.tla` (CI) holds in all four
combinations with `Ids = {1, 2}` and two calls, and with three calls (about 2 minutes, React 19 with StrictMode). Real React agrees: the four
controls of the repro (a toast closes by itself; `dismiss(id)` followed by a late `toast(id)`;
`toast(id)` on a toast that is not leaving; hover pauses the timer and leaving the list resumes
it) pass on both versions.

Bounds: one id with three store calls, or an id with a duration with two; one `<Toaster>`; a
close button, a hover, a press and a hotkey as events; two mounts of a toast. A pass is "no
violation within these bounds". The pointer scenarios (`hotkey`, `press`) check only the
invariants of the pointer, because the search with every invariant does not end in 200 s.

## Model mistakes met on the way

* The first model let a 4 s auto-close timer fire between a commit and the passive effects of
  the same toast. The counterexample (a toast removed before it had mounted) cannot happen in a browser.
  `TasksWait` forbids it.
* The first model let a 0 ms timeout fire after two animation frames; it then reported a
  toast that stays after `toast.dismiss(id)`. `FramesWait` forbids it.
* The store's internal call to `dismiss` from `removeToast` first counted as a call by the app,
  which hid bug 2 (the invariant compared with the wrong "last call"). It no longer does.
* A click on the close button before the toast's passive effects ran gave a ghost height with
  no cause in the code; the button is now offered after `mounted`.
* A first model with a counter for every task and object had millions of states; tasks of one name
  are now numbered by a flag, and an `obj` is one of four numbers.

## Rerun

```sh
node tests/models.mjs                                    # from the repo root: all models, as CI does
cd examples/sonner
./scenarios.sh                                           # the seven scenarios, 4 combinations each
./scenarios.sh dismiss                                   # one of them
./run.sh SonnerHolds                                     # the invariants that hold
cd repro && npm run install:all && npm test              # real React 18.3.1 and 19.3.1
```

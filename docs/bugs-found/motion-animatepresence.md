# Motion AnimatePresence 15.0.3

**Project:** [motiondivision/motion](https://github.com/motiondivision/motion), package
`framer-motion` 15.0.3, tag `v15.0.3` (the latest release),
commit `98447b3b9c455f06ab9d3fbe3694f6ba55b2adeb`. Read-only clone; the model quotes no
project code beyond one-line comments with the source name.
**Checked with:** Manyan 0.38.0, React.tla 0.2.0, real React 18.3.1 and 19.3.1 on
jsdom 26.1.0.
**Result:** 3 bugs, all reproduced in real React (1 medium, 2 low). Two are in how
`AnimatePresence` treats a call of `safeToRemove` that comes at the wrong time (before its
bookkeeping exists, or from an earlier exit), one is `onExitComplete` firing while an exit
has just started. The diff of children, `mode="wait"`, a child re-added while it exits,
StrictMode, and `onExitComplete` for the usual orders: no violation within the bounds.

Everything is in [`examples/motion-animatepresence/`](../../examples/motion-animatepresence).

## What was modelled

Sources: `AnimatePresence/index.tsx` (275 lines), `PresenceChild.tsx` (138) and
`use-presence.ts` (93) of the tag, 506 lines, and the exit feature
(`motion/features/animation/exit.ts`, 96) for what a `motion` child does. Why these: the
`exitComplete` Map, the diff that runs during render, and the layout and passive effects
that write and read them are where timing decides what happens, and they are small.

| model | what it holds |
|---|---|
| `AnimatePresence.tla` | `AnimatePresence`: the render-phase diff (`presentChildren !== diffedChildren`, exiting children re-inserted after the child they followed, "remove all at once", `mode="wait"`), `exitComplete`, `exitingComponents`, `onExit`, the layout effect that sets and deletes entries, `pendingExitComplete` and the passive effect whose cleanup calls it. `PresenceChild`: `presenceChildren`, `register`, `onExitComplete`, `isPresentRef`, `onExitCompleteRef`, the `useMemo` that resets the Map, the effect for a child without `usePresence`. A child with `usePresence` and the effect of its JSDoc. A parent with two keys that it adds and removes, re-renders, or unmounts with the tree. |
| `AnimatePresenceLayout.tla` | the same, with a child that calls `safeToRemove` in a layout effect |
| `AnimatePresenceFixed.tla`, `AnimatePresenceFixedLayout.tla` | `Fixed = TRUE`: the changes below |

**Not modelled:** `PopChild` and `mode="popLayout"` (DOM measures and styles; it has no
presence bookkeeping of its own), `propagate` and nested `AnimatePresence`, `custom`,
`initial`, `presenceAffectsLayout`, `forceRender` of `LayoutGroupContext`, `motion`
components and their exit animations (a child with a timer stands for them; Motion's own
`ExitAnimationFeature` guards against a late exit, see bug 2), more than one component
with `usePresence` in a child, an order of children other than "a" before "b", `mode="wait"`
with more than one child (Motion warns), transitions and concurrent rendering (the model
renders what is urgent).
Stand-ins, because React.tla does not model them: a function component that sets state in
render ([#128](https://github.com/soasme/React.tla/issues/128): `AnimatePresence` is a
class, its three states live in the world and a last child writes them in its layout
effect, so a render that React drops writes nothing), a world field that holds an
instance id ([#129](https://github.com/soasme/React.tla/issues/129): kept in a set),
the `useMemo` that resets `presenceChildren` during render (a layout effect of a child
rendered first), and a ref read by `Render`
([#86](https://github.com/soasme/React.tla/issues/86): the Map is in the world).

## Invariants

| invariant | in React terms |
|---|---|
| `NoZombies` | at rest and with no exit timer running, no child on screen has `isPresent` false |
| `ShowsPresent` | at rest, `AnimatePresence` shows exactly the keys its parent gave it |
| `NoRemount` | a child that is rendered and stays present is never dropped (and so remounted), the bug of #3746 |
| `NoPrematureRemoval` | a child is not removed while its current exit still runs |
| `NoEarlyExitComplete` | `onExitComplete` does not fire while a child's exit is incomplete |
| `NoLostExitComplete` | at rest, once every exit is complete, `onExitComplete` has been called |

Each invariant was shown able to fail. A child that calls `safeToRemove` in a layout effect
fails `NoZombies` and `ShowsPresent`; the mode of `wait` applied to `sync` fails `NoRemount`;
not clearing `pendingExitComplete` fails `NoLostExitComplete`; never clearing `animating`
fails `NoPrematureRemoval`.

Bounds: five events of the parent (a key toggled, re-render, unmount; in `wait` mode a key
shown, replaced, hidden), at most 5 mounts of one place and 5 timers in flight. `Fixed`:
7566 distinct states (`sync`), 3439 (`wait`), 465 with the layout-effect child, searched
to the end; the setup of the matrix (four events) holds a few thousand. Those with no
violation are no-violation results within the bounds. Checked on React 18 and 19, StrictMode
on and off, with the child clearing its timer or not, calling `safeToRemove` in a layout
effect or not, and a child without `usePresence` (336 runs of `run.mjs`; also under TLC
1.8.0 for the four models of `tlasm.json`).

## Bugs

Steps are what the parent, the timers and React do, in order. The model fails the same way
on React 18 and 19, with StrictMode on and off. Repro tests are in
`examples/motion-animatepresence/repro.test.mjs`; the child is the one of the JSDoc of
`usePresence` (`!isPresent && setTimeout(safeToRemove, 1000)`), with the timers fired by
hand. The output below is React 19.3.1; 18.3.1 gives the same (6 of 12 tests fail, with
StrictMode on and off).

### 1. `safeToRemove` called in a layout effect: the child is never removed · medium

*Invariants:* `NoZombies`, `ShowsPresent`. *Model:* `AnimatePresenceLayout.tla`
(`LayoutExit = TRUE`; 1 parent event). *Source:* `index.tsx` `onExit`
(`if (exitComplete.has(key))`) and the layout effect that calls `exitComplete.set(key, false)`;
`use-presence.ts` `safeToRemove`.

Steps (6 states): a child that uses `usePresence` calls `safeToRemove()` from a
`useLayoutEffect` when `isPresent` turns false. The parent removes the child.
`AnimatePresence` renders it with `isPresent` false. In the commit, the layout effect of
the child runs first (children before parents) and calls `onExit(key)`, which finds no
entry in `exitComplete` and returns. Then the layout effect of `AnimatePresence` sets
`exitComplete.set(key, false)`. Nothing calls `safeToRemove` again, the effect's
dependency is `[isPresent]`, and `PresenceChild`'s own effect waits for a child with no
registration. The child stays on screen with `isPresent` false for ever, and
`onExitComplete` never fires. A `motion` child is not affected: its exit resolves in a
promise, after the commit. A child that calls `safeToRemove` in a passive effect (the
control) is removed.

```
not ok 2 - strict=false: safeToRemove from a layout effect removes the child
    the removed child is still on screen
    + actual - expected
    +   'a'
    -   []
```

*Upstream:* not reported. Related, by title: [#3454](https://github.com/motiondivision/motion/pull/3454)
(closed, "Fix duplicate exit animation processing in AnimatePresence", which added the
`exitingComponents` guard and the `has(key)` check), [#4176](https://github.com/motiondivision/motion/issues/4176)
(open, a child stuck when its last `usePresence` consumer unmounts mid-exit: another path
to the same symptom).

*Fix, in the model (`Fixed = TRUE`):* `onExit` creates the entry when there is none,
instead of returning. The layout effect keeps a `true` entry (`!== true`), so the exit is
complete when the effect has run. No violation with five events.

### 2. A `safeToRemove` of an earlier exit ends the next exit of the same child · low

*Invariant:* `NoPrematureRemoval`. *Model:* `AnimatePresence.tla` (`CleanupAnim = FALSE`;
3 parent events). *Source:* `PresenceChild.tsx` `context.onExitComplete`,
`use-presence.ts` `safeToRemove` (`useCallback` over `onExitComplete`), `index.tsx` `onExit`.

Steps (14 states): the child follows the JSDoc of `usePresence`: when `isPresent` is false
it starts a timer for `safeToRemove`, and does not clear it. The parent removes the child
(timer 1), shows it again (`isPresent` true; the timer is not cleared), and removes it
again (timer 2). Timer 1 fires: its `safeToRemove` is that of the first exit. It calls
`onExitComplete(id)` of that render's context, which sets `presenceChildren` to done and
calls `onExit(key)`. `onExit` looks at the key only: `exitComplete` has an entry (set to
false by the second exit), so it marks the key done, and `AnimatePresence` removes the
child. The second exit, whose timer has not fired, is cut short, and `onExitComplete`
fires early. Timer 2 later calls into a removed child.

```
not ok 4 - strict=false: a timer of the first exit while the child exits again, JSDoc pattern
    the second exit is still running, the child stays
    + actual - expected
    +   []
    -   [ 'a' ]
```

A child that clears the timer when `isPresent` turns true again (the control) is not
affected. Motion's own `ExitAnimationFeature` is not: it keeps the exit promise and
returns when `this.exit !== exit`. The library hands out a `safeToRemove` that is valid for
one exit and cannot tell that it is stale, and its documentation shows the pattern that
leaves it live. Low: the exit animation of the second exit is cut short, in a narrow
window (a child toggled twice within one exit).

*Upstream:* not reported. Related, by title: [#2801](https://github.com/motiondivision/motion/issues/2801)
(closed, "`safeToRemove` Callback Recreated on Parent Re-render").

*Fix, in the model (`Fixed = TRUE`):* the context counts the changes of `isPresent`, and a
`safeToRemove` from an earlier change does nothing. No violation with five events.

### 3. `onExitComplete` fires while another child has just started to exit · low

*Invariant:* `NoEarlyExitComplete`. *Model:* `AnimatePresence.tla` (2 parent events; also
with `CleanupAnim = TRUE` and for a child without `usePresence`). *Source:* `index.tsx`
`onExit` (`pendingExitComplete.current = onExitComplete`) and the effect whose cleanup
runs it.

Steps (10 states, `mode="sync"`): children a and b. The parent removes a. When a's exit is
done, `onExit` sees that every entry of `exitComplete` is complete, calls
`setDiffedChildren([])` and stores `onExitComplete` in `pendingExitComplete`. Before React
renders that update, the parent removes b (one batch). The render diffs again: b is
exiting and incomplete, so a, though done, stays rendered ("remove them all at once"). The
cleanup of the effect keyed on `renderedChildren` runs `pendingExitComplete` in that
commit. `onExitComplete` fires while b's exit has just started, and fires again when b is
done: two calls, the first at a moment when an exit is in progress. (The window is the
time between a timer or animation callback and the render of its update; the test puts the
two in one `act`.)

```
not ok 5 - strict=false: onExitComplete fires while another child exits (one batch)
    onExitComplete fired while b is still exiting
    + actual - expected
    + 1
    - 0
```

The control (a done, render, then b removed) calls it once for each, as it should.

*Upstream:* not reported. Related, by title: [#2538](https://github.com/motiondivision/motion/issues/2538)
(closed, "The `onExitComplete` callback of `AnimatePresence` gets called before child
unmount"), [#3925](https://github.com/motiondivision/motion/pull/3925) (closed, "Fire
AnimatePresence onExitComplete after exiting children unmount", which moved the call to
the effect cleanup).

*Fix, in the model (`Fixed = TRUE`):* the cleanup runs `pendingExitComplete` only when no
entry of `exitComplete` is false, and keeps it for the next completion otherwise. No
violation with five events.

## Checked, no violation

* A child removed, re-added while its exit runs, and removed again, with a child that
  clears its timer: ends showing the parent's keys, with no child left exiting
  (`NoZombies`, `ShowsPresent`), and `onExitComplete` called once for each full exit.
* `mode="wait"` with one child replaced, hidden and shown at any point of the exit: the new
  child shows once the exit ends, and the old one is never shown again (all six invariants,
  with the child that clears its timer, React 18 and 19, StrictMode).
* Two children that exit in either order; an exit that completes while another starts, for
  the render (the diff keeps the finished one until all are done).
* StrictMode's mount, unmount, mount: the registrations of `usePresence` and the Map
  survive it (`NoZombies`, `NoLostExitComplete`).
* Unmounting `AnimatePresence` during an exit: the pending `onExitComplete` still runs, and
  no child is flagged as removed early.
* A child without `usePresence`: removed at once by `PresenceChild`'s effect, in both modes.
* The `#3746` case (exiting children re-inserted at the wrong index and present children
  pushed to a new position): no present child is dropped (`NoRemount`).

## Rerun

```sh
pip install manyan==0.38.0
cd examples/motion-animatepresence
node run.mjs                                                       # all invariants, all setups, about 4 minutes
manyan -DTLA-Library=../../modules -noGenerateSpecTE AnimatePresence.tla   # exit status 12
npm install
for v in 18 19; do npm run react:$v && npm test; done             # 6 of 12 fail, the 3 bugs
```

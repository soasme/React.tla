# @radix-ui/react-presence 1.1.17

**Project:** [radix-ui/primitives](https://github.com/radix-ui/primitives), package
`@radix-ui/react-presence` 1.1.17 (the latest release on npm), commit
`ae67d893d5baa65cd3fd155447dce618f0ab3802` ("New release (#4462)"). Read-only clone;
the model quotes no project code beyond one-line comments with the source line.
**Checked with:** Manyan 0.38.1 (CI: 0.38.0) and TLC 1.8.0, React.tla 0.2.0, real
React 18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 2 bugs, both low severity, both reproduced in real React. They share a
root cause: `handleAnimationEnd` decides that an `animationcancel` or `animationend`
belongs to the current animation by its name alone. The state machine, the refs, the
listeners, a new node during an exit animation, unmount, and StrictMode: no violation
within the bounds.

Everything is in [`examples/radix-presence/`](../../examples/radix-presence).

## What was modelled

Sources: `packages/react/presence/src/presence.tsx` (about 300 lines, about 200 of
code) and `use-state-machine.tsx` (35), which is all of the package.

| part | what is in the model |
|---|---|
| `useStateMachine` | `stateRef` and `useState`; `send` reads `stateRef`, writes it at once and calls `setState`; an event without a transition changes nothing |
| `usePresence` | the three states and their events; the layout effect that sends `ANIMATION_END` when no listener is attached; the passive effect on `state` that stores `prevAnimationName` (from `mountAnimationName` if it is set); the layout effect on `present` (`MOUNT`, `UNMOUNT`, `ANIMATION_OUT` from `prevAnimationName !== currentAnimationName`); `prevPresentRef` |
| the ref callback | with a node: `getComputedStyle`, `mountAnimationNameRef`, the three listeners added; with `null`: the listeners removed, `stylesRef` cleared, and the `queueMicrotask` that sends `ANIMATION_END` when the node was not replaced |
| the listeners | `animationstart` stores the current name; `animationend` and `animationcancel` send `ANIMATION_END` when `event.target` is the node and the current name `includes` the event's name |
| the consumer | a Dialog-like page: `<Presence present={open}>` around content whose `data-state` is `open` or `closed` from the same `open`, and CSS with an animation name for each state. The page toggles `open`, gives the content a new key (a new DOM node), and unmounts the Presence |
| the browser | one CSS animation per node, started by the `data-state` the node has, cancelled when it changes; `animationstart`, `animationcancel` and `animationend` are queued in order and dispatched one task at a time, so any of them can come before or after a click or a render; the `queueMicrotask` callback runs before the next task or click |

**Not modelled:** `display: none` (the branch that unmounts at once); the `animation-fill-mode`
change that avoids a flash and its `setTimeout`; delays and durations (an animation
ends at any time, or its events come late); several animations on one node (the
name list); children given as a function (`forceMount`, which `Collapsible` uses), so
the node never unmounts; `useStableComposedRefs` (the consumer's own refs); an owner
window other than `window`; `CSS.escape` (the names have nothing to escape); the
consumers other than the Dialog-like page (`Dialog`, `Collapsible`, `Select`,
`Tooltip` and the rest pass `present` and set `data-state` in the same way, but none
of their code is modelled); a browser that skips the events (no keyframes for the
name), where Presence waits for an `animationend` that never comes. The `Task` of
React.tla stands for the browser's queue, and the microtask is a counter in the world
([#117](https://github.com/soasme/React.tla/issues/117)). A new node for a new key is
`[Host(...) EXCEPT !.key = ...]`
([#118](https://github.com/soasme/React.tla/issues/118)). The listeners are a field of
the world, and the browser's events reach them through tasks
([#40](https://github.com/soasme/React.tla/issues/40),
[#102](https://github.com/soasme/React.tla/issues/102)); the DOM node is a number
([#69](https://github.com/soasme/React.tla/issues/69),
[#41](https://github.com/soasme/React.tla/issues/41)).

## Invariants

| invariant | in React terms |
|---|---|
| `GoneAfterExit` | at rest (React idle, no event queued, no animation running), a Presence whose `present` is false is `unmounted`: no content stays after its exit animation |
| `ShownWhileOpen` | at rest, a Presence whose `present` is true is `mounted` and its node is on the screen |
| `ExitNotCut` | `ANIMATION_END` is never sent while the exit animation of the node still runs: the exit animation is not cut short |
| `RefIsState` | at rest, `stateRef` of `useStateMachine` is the `state` React shows |
| `ListenersMatchNode` | at rest, the three listeners are on the node that is on the screen, and on no other |
| `NoLeakAfterUnmount` | once the Presence is unmounted, no listener and no node are left |

Each invariant was shown able to fail: `mutations.sh` breaks one line of the model for
each of the five at-rest invariants (`ANIMATION_END` never sent, `MOUNT` never sent,
`stateRef` not written, the listeners not removed with the node, not removed at
unmount) and each one is violated. `ExitNotCut` fails on the model as written
(bugs 1 and 2).

## Bugs

### 1. The `animationcancel` of the enter animation ends the exit animation, when its name is a substring of the exit animation's

`handleAnimationEnd` (`presence.tsx:130-167`) takes an event for the current
animation when `currentAnimationName.includes(CSS.escape(event.animationName))`
(`:134`). `String.prototype.includes` tests for a substring, so with `animation-name:
fade` for `[data-state=open]` and `fadeOut` for `[data-state=closed]` the name `fade`
is "current" while `fadeOut` runs.

Counterexample (`Presence.tla` with `Prefix = TRUE`, two page events):

1. The Presence is mounted with `present` true. The enter animation `fade` starts
   (`animationstart`); the page has not finished it.
2. The user closes the dialog: `present` false, `data-state` closed. The layout effect
   on `present` reads the computed name `fadeOut`, which differs from `prevAnimationName`
   `fade`, and sends `ANIMATION_OUT`: `unmountSuspended`. The content stays.
3. The browser cancels the enter animation and starts the exit animation. It
   dispatches `animationcancel` with `animationName` `fade` to the node. The comment at
   `:126` says this happens.
4. `handleAnimationEnd` runs with the current name `fadeOut`. `"fadeOut".includes("fade")`
   is true, `event.target === node`: it sends `ANIMATION_END`. State `unmounted`, the
   node is removed, with the exit animation (`fadeOut`) still running. `ExitNotCut`
   fails.

What the user sees: a dialog closed within its enter animation (the animation is often
200 to 300 ms) disappears at once instead of fading out. It needs an enter name that is
a substring of the exit name (`fade` and `fadeOut`, `slide` and `slideOut`,
`slideDown` and `slideDownUp`); `overlayShow` and `overlayHide`, the names of the Radix
documentation, are not affected.

Real React (`repro.test.mjs`; jsdom has no animation engine, so the test dispatches the events
a browser sends, with the library's own listeners; its `getComputedStyle` is made live,
as a browser's is, and `CSS.escape` is a stand-in):

```sh
cd examples/radix-presence && npm install
for v in 18 19; do npm run react:$v && npm test; done
```

On React 18.3.1 and on 19.3.1, StrictMode on and off, the bug test fails with `the
exit animation is still running: the content must stay`. The control with the exit name
`hide` passes:

```
# react 19.3.1 @radix-ui/react-presence 1.1.17
ok 4 - strict=false: close during the enter animation, control: exit name "hide" does not contain "fade"
not ok 5 - strict=false: close during the enter animation, exit name "fadeOut" contains "fade"
  error: 'the exit animation is still running: the content must stay'
```

**Severity:** low (cosmetic: the exit animation is skipped; the window is a close during
the enter animation, with overlapping names).
**Upstream:** a fix is proposed in the closed, unmerged
[radix-ui/primitives#4236](https://github.com/radix-ui/primitives/pull/4236) ("presence:
Fix exit animation skipped for overlapping animation names", it compares whole names);
`main` at `c86dc05e` still has the `includes`. No issue.
**Fix:** compare whole names: split the computed `animation-name` on commas and look for
`event.animationName` in the list. With this change the two bug tests pass (see the end of bug 2).

### 2. The late event of an earlier exit animation ends the current one, when both have the same name

The handler reads the style when the event is dispatched, not when the animation
started. A browser reports the events of every style change since the last frame in one
step. After close, reopen, close within one frame, the node has run two exit animations
of the same name, and the `animationcancel` of the first (cancelled by the reopen) is
dispatched while the second runs.

Counterexample (`Presence.tla`, `Prefix = FALSE`, three page events), as one trace:

1. `present` true, state `mounted`; the page sets it to false, true, false in three
   commits before the browser's next frame. The state goes `unmountSuspended`,
   `mounted` (`MOUNT`), `unmountSuspended` (`ANIMATION_OUT`). Each commit changes the
   node's `data-state` and so its animation.
2. The browser dispatches, in order: `animationcancel fade`, `animationstart hide`,
   `animationcancel hide` (the first exit animation, cancelled by the reopen),
   `animationstart fade`, `animationcancel fade`, `animationstart hide`.
3. At `animationcancel hide` the current name is `hide` (the second exit animation).
   `isCurrentAnimation` is true: `ANIMATION_END`, `unmounted`. The second exit animation
   is cut. `ExitNotCut` fails. Two page events are not enough: the check passes with
   `MaxEvents = 2`.

Real React (the same command): the bug test fails with `exit animation 2 is still
running: the content must stay`; the control that delivers only the events of the
second exit animation passes:

```
ok 6 - strict=false: close, reopen, close within a frame, control: only the second exit animation reports
not ok 7 - strict=false: close, reopen, close within a frame, events of the first exit animation arrive late
  error: 'exit animation 2 is still running: the content must stay'
```

**Severity:** low (cosmetic; the content is removed early after three changes of `present`
within one frame).
**Upstream:** not reported. Whole-name matching, as in #4236, does not fix it: the names are equal.
**Fix:** with the whole-name comparison of bug 1, also require that no animation of that
name is still unfinished on the node:
`!node.getAnimations().some(a => a.animationName === event.animationName && a.playState !== 'finished')`
(`playState` matters: a finished animation with `animation-fill-mode: forwards` is still
listed). In the model, `IsCurrent` with `Fixed = TRUE` is this, and the six invariants hold
with it. In real React, `npm run test:patched` runs the same 14 tests on a copy of the
installed package with this one line changed (written next to it in `node_modules`, not
committed): all 14 pass on React 18.3.1 and on 19.3.1. jsdom has no `getAnimations`, so
the tests say which animations run.

## What held

At rest, on React 18 and 19, StrictMode on and off, `GoneAfterExit`, `ShownWhileOpen`,
`RefIsState`, `ListenersMatchNode` and `NoLeakAfterUnmount` hold for up to three page
events (toggle `present`, new key, unmount) with: an enter and an exit animation; an
exit animation of a name that contains the enter name; no exit animation; no enter
animation. So, within the bounds: a close and a reopen in any order with the events
of either animation; a node replaced during an exit animation (the microtask does not end
the animation); an unmount during an animation (no listener is left); `stateRef` and
`state` agree; `prevAnimationName` stays right across `MOUNT` and a new node. The fuzz
test (`fuzz.mjs`, a stand-in browser with the model's assumptions: one node, one animation,
events in order) agrees on the real package: on React 18.3.1 and on 19.3.1, 1200 runs of
14 random steps each (two seeds, StrictMode off and on), none ends with the content in
the wrong place. Broken on purpose, by dropping every `animationend`, it fails 47 of 100 runs.

## Checks

`./run.sh`: 40 runs, every exit code as expected.

| setup (3 page events, unless said) | invariants | result |
|---|---|---|
| enter and exit animation, new key, unmount | the five at-rest invariants | hold |
| the same, exit name contains the enter name | the five | hold |
| the same without an exit animation; without an enter animation | the five | hold |
| two page events, exit name `hide` | `ExitNotCut` | holds |
| two page events, exit name `fadeOut` | `ExitNotCut` | violated (bug 1) |
| three page events, exit name `hide` | `ExitNotCut` | violated (bug 2) |
| without an exit animation | `ExitNotCut` | holds |
| with `Fixed = TRUE`, either exit name | all six | hold |

Each setup runs on React 18 and 19, StrictMode on and off. The bounds: at most three page
events (`MaxEvents`), and `Bounded(MaxEvents + 1, MaxEvents + 4)`: an instance mounts at
most four times at one place and at most seven tasks are in flight, which cuts a run
that goes past either. Four page events were not checked with these bounds (a run with StrictMode on
did not finish in ten minutes); with the narrower `Bounded(3, 6)` they
held for the five at-rest invariants, and three toggles also give bug 2. TLC 1.8.0 gives the same results as Manyan for the two models
of `tlasm.json` (`MaxEvents = 3`, StrictMode off).

## Reproduce

```sh
cd examples/radix-presence
manyan -add https://github.com/soasme/React.tla
manyan -noGenerateSpecTE Presence.tla        # ExitNotCut is violated, exit status 12
manyan -noGenerateSpecTE PresenceFixed.tla   # holds
./run.sh && ./mutations.sh
npm install
for v in 18 19; do npm run react:$v && npm test; node fuzz.mjs; done
```

## Gaps in React.tla found on the way

- [#117](https://github.com/soasme/React.tla/issues/117): a `queueMicrotask` callback that runs before the next task and before React's scheduled render.
- [#118](https://github.com/soasme/React.tla/issues/118): a key on a `Host` element, so that a new key remounts the DOM node and calls its ref callback.
- Open before this scan, met again: [#40](https://github.com/soasme/React.tla/issues/40) and [#102](https://github.com/soasme/React.tla/issues/102) (the browser's events reach listeners that an instance added), [#69](https://github.com/soasme/React.tla/issues/69) and [#41](https://github.com/soasme/React.tla/issues/41) (the DOM node a ref callback gets), [#75](https://github.com/soasme/React.tla/issues/75) (order of tasks).

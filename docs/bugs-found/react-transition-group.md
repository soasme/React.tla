# react-transition-group 4.4.5

**Project:** [reactjs/react-transition-group](https://github.com/reactjs/react-transition-group),
package `react-transition-group` 4.4.5, tag `v4.4.5` (the latest release),
commit `4cb51a9be0ebf508cb8f6506452097f7ebb874fe`. Read-only clone; the models
quote no project code beyond one-line comments with the source name.
**Checked with:** Manyan 0.38.0, React.tla 0.2.0, real React 18.3.1 and 19.3.1 on
jsdom 26.1.0.
**Result:** 3 bugs, all reproduced in real React. Two come from the models
(class names left on the node when `enter={false}` or `exit={false}`), one from
running the code (`findDOMNode` on React 19). `<TransitionGroup>`'s bookkeeping,
the status machine, the timers, `in` toggled mid-transition and `unmountOnExit`:
no violation within the bounds.

Everything is in [`examples/react-transition-group/`](../../examples/react-transition-group).

## What was modelled

Sources: `src/Transition.js` (622 lines, about 330 of code), `src/CSSTransition.js`
(378, about 170 of code), `src/TransitionGroup.js` (171) and
`src/utils/ChildMapping.js` (about 130) of the tag.

| model | what it holds |
|---|---|
| `CSSTransition.tla` | one class for `<CSSTransition>` over `<Transition>`: `constructor`, `getDerivedStateFromProps`, `componentDidMount`, `componentDidUpdate`, `componentWillUnmount`, `updateStatus`, `performEnter`, `performExit`, `safeSetState`, `setNextCallback`, `cancelNextCallback`, `onTransitionEnd`, and CSSTransition's `appliedClasses` with `addClass` and `removeClasses`. A parent toggles `in`, re-renders with new props, and unmounts it. The timer of `timeout` is a task. The class names of the DOM node are a set in `world`. Props of the `.cfg`: `enter`, `exit`, `appear`, `unmountOnExit`, first `in`. |
| `TransitionGroup.tla` | `TransitionGroup` (`getDerivedStateFromProps` with `getInitialChildMapping` and `getNextChildMapping`, `handleExited`, `this.mounted`, the `isMounting` context) over two keyed children, each a `Transition` as above, that a parent adds and removes; the group can be unmounted. |

**Not modelled:** `addEndListener`; `nodeRef` and `findDOMNode` (the node is always
there, and see bug 3); a `timeout` of `null`, an object, or different for enter and
exit (every timer may fire in any order against the others, see
[#38](https://github.com/soasme/React.tla/issues/38)); `config.disabled`; class
names given as an object; children as a function; the user's `onEnter...onExited`
callbacks; `mountOnEnter`; `ReplaceTransition` and `SwitchTransition`; `childFactory`;
a group with more than two keys, or with a `component` of `null`. The length of
`timeout` is not modelled, so a transition is cut short at any point. A cancelled
timer is cancelled in the model; in the source it stays and finds its callback
inactive, which is the same.
Two stand-ins, because React.tla does not model them: the callback of
`this.setState(next, callback)` is a second state field that `componentDidUpdate`
runs ([#66](https://github.com/soasme/React.tla/issues/66)), and
`contextType` is a prop ([#67](https://github.com/soasme/React.tla/issues/67)).
Other gaps: [#68](https://github.com/soasme/React.tla/issues/68),
[#69](https://github.com/soasme/React.tla/issues/69).

## Invariants

| invariant | in React terms |
|---|---|
| `StatusFollowsIn` | when React is at rest and no transition callback is pending, `in` true means `entered`, and `in` false means `exited` (`unmounted` with `unmountOnExit`) |
| `NeverStuck` | at rest, a transition in progress (`entering`, `exiting`) has a timer that will end it |
| `ClassesFollowStatus` | at rest, a node that is `entered` has no class but `*-enter-done` and `*-appear-done`; one that is `exited` has no class but `*-exit-done` |
| `NoCallbackAfterUnmount` | once the transition is unmounted, none of its callbacks runs, StrictMode included |
| `GroupShowsChildren` | at rest, the group shows exactly the keys its parent gave it |
| `EveryChildEntered` | at rest, every child of the group has `entered` |
| `NoGhosts` | at rest, the group holds no child that is leaving |
| `NeverStuck` (group) | the same as above, for each child |

Each invariant was shown able to fail: dropping the timer of `onTransitionEnd`,
the `cancelNextCallback` in `componentWillUnmount`, the `unmountOnExit` branch of
`updateStatus`, or the removal in `handleExited` makes the matching invariant fail
with exit status 12.

Bounds: eight parent events (`in` toggled, re-render, unmount, or a key added or
removed), at most 2 mounts and 4 timers in flight for the transition (3 and 4 for
the group). `CSSTransitionClean`: 1040 distinct states; `TransitionGroup`: 12403;
both searched to the end, so these are no-violation results within those bounds.
Checked on React 18 and 19, StrictMode on and off (80 runs of `run.sh`).

## Bugs

"Steps" are what the parent, the timers and React do, in order. Both models fail the
same way on React 18 and 19, with StrictMode on and off. Repro tests are in
`examples/react-transition-group/repro/repro.test.mjs`; the output shown is from
`REPRO_DIR=react-19.3.1 node --test repro.test.mjs`, and React 18.3.1 gives the
same (all tests but 4). StrictMode (`STRICT=1`) too.

### 1. `enter={false}`: the exit classes stay on the node · medium

*Invariant:* `ClassesFollowStatus`. *Model:* `CSSTransition.tla` (`Enter = FALSE`).
*Source:* `Transition.js` `performEnter`, `CSSTransition.js` `onEnter`, `onEntered`.

Steps (about 8 states): `in` is true and the node is `entered`. The parent sets
`in` false: `performExit` calls `onExit` (class `exit`) and, after the commit,
`onExiting` (`exit-active`). Before the timer ends, the parent sets `in` true.
`componentDidUpdate` cancels the timer and calls `performEnter`. With
`enter={false}` it goes straight to `safeSetState({ status: ENTERED })` and never
calls `onEnter`, the only place that removes the `exit` classes. `onEntered` then
adds `enter-done`. The node is `entered` and has `exit exit-active enter-done`. If
the exit had finished instead, it has `exit-done enter-done` (test 1b). The same
with `<TransitionGroup enter={false}>` (test 3). The classes stay until the next
exit. CSS such as `.f-exit-active { opacity: 0 }` leaves a visible, entered
element hidden or half transitioned.

Real React, test 1 (`enter={false}`: in, out, back in after 10 ms of a 40 ms
exit, then at rest):

```
not ok 1 - 1. enter={false}: an exit that is cut short by `in` leaves the exit classes
    + actual - expected
    +   'f-exit',
    +   'f-exit-active'
not ok 2 - 1b. enter={false}: after a whole exit, in again has both exit-done and enter-done
    +   'f-exit-done'
not ok 4 - 3. the same as 1 for a child of <TransitionGroup enter={false}>
    +   'f-exit',
    +   'f-exit-active'
```

(the expected value is `['f-enter-done']`, which the diff leaves out).

*Upstream:* reported in part:
[#341](https://github.com/reactjs/react-transition-group/issues/341) (open, "both
`-exit-done` and `-enter-done` after 2 transitions" with `enter` and `exit` false;
the same code path) and the pull request
[#590](https://github.com/reactjs/react-transition-group/pull/590) (open, a test for
it). The in-flight form (`exit exit-active` left behind) is not reported.

*Fix, checked:* in `CSSTransition`, `onEntered` removes the `exit` classes too
(`CSSTransitionFixed.tla`, `Fixed = TRUE`). With that one line patched into the
installed package, tests 1, 1b, 2 and 3 pass on React 18.3.1 and 19.3.1.

### 2. `exit={false}`: the enter classes stay on the node · medium

*Invariant:* `ClassesFollowStatus`. *Model:* `CSSTransitionNoExit.tla`
(`Exit = FALSE`). *Source:* `Transition.js` `performExit`, `CSSTransition.js`
`onExit`, `onExited`.

Steps (about 12 states): `in` true, then false: with `exit={false}` `performExit`
sets `EXITED` and never calls `onExit`, which removes the `appear` and `enter`
classes; `onExited` adds `exit-done`. `in` true again: `enter`, `enter-active`. Before
the timer ends, `in` false: the timer is cancelled, `exit={false}` skips `onExit`,
and `onExited` adds `exit-done`. The node is `exited` and has
`enter enter-active exit-done`. A finished enter followed by `exit={false}` leaves
`enter-done exit-done` the same way.

```
not ok 3 - 2. exit={false}: an enter that is cut short by `in` leaves the enter classes
    +   'f-enter',
    +   'f-enter-active',
```

(the expected value is `['f-exit-done']`).

*Upstream:* the same cause as bug 1, so
[#341](https://github.com/reactjs/react-transition-group/issues/341) (open) and
[#590](https://github.com/reactjs/react-transition-group/pull/590) (open) cover the
`enter-done` with `exit-done` form. The in-flight form (`enter enter-active` left
behind) is not reported.

*Fix, checked:* `onExited` removes the `appear` and `enter` classes too.

### 3. React 19: `<CSSTransition>` and `<Transition>` without `nodeRef` throw · high

*Not from a model:* found by running the code on React 19; React.tla has no DOM
node of a class instance ([#69](https://github.com/soasme/React.tla/issues/69)).
*Source:* `Transition.js` `performEnter`, `performExit`, `onTransitionEnd`
(`ReactDOM.findDOMNode(this)`); the package's `peerDependencies` allow
`react >=16.6.0`.

Steps: the app renders `<CSSTransition in timeout classNames="f">` on React 19
without a `nodeRef`. Mounting with `in` true does not call `findDOMNode`. The first
`in` false does, in `performExit`, and React 19 removed it.

```
not ok 5 - 4. React 19: <CSSTransition> without nodeRef calls ReactDOM.findDOMNode, which React 19 removed
    + '_reactDom.default.findDOMNode is not a function'
    - null
```

On React 18.3.1 the test passes. The error is thrown from `componentDidUpdate`, so
the tree up to the nearest error boundary is removed.

*Upstream:* reported:
[#918](https://github.com/reactjs/react-transition-group/issues/918) (open) and the
pull request [#915](https://github.com/reactjs/react-transition-group/pull/915)
(open, "support React19"). The workaround is `nodeRef` on every transition.

## Checked, no violation

* `in` toggled at any point of an enter or an exit, with `timeout`, any number of
  times: ends in the status `in` says, with a timer for every transition in
  progress (`StatusFollowsIn`, `NeverStuck`).
* A parent re-render with unchanged `in`, between any two steps (the model's
  `rerender`): no transition is cancelled or restarted.
* `unmountOnExit`, with and without `appear`: the node is gone after the exit, and
  comes back with the right classes.
* StrictMode's mount, unmount, mount of a class: no timer or callback of the first
  mount survives (`NoCallbackAfterUnmount`, `NeverStuck`).
* Unmount during a transition: no callback runs afterwards.
* `TransitionGroup` with a child added, removed, re-added while leaving, removed
  again, the group unmounted: it ends showing the parent's keys, each `entered`,
  with no child left leaving; real React confirms it for a sequence of such steps
  (the last control test), and `repro/fuzz.mjs`, 300 random sequences of adds and
  removes with random `enter`, `exit`, `appear` and StrictMode on each React
  version, found no wrong set of keys (`badKeys 0`), only the class names of bugs 1
  and 2.

## Rerun

```sh
cd examples/react-transition-group
manyan -DTLA-Library=../../modules -noGenerateSpecTE CSSTransition.tla   # exit status 12
./run.sh CSSTransitionClean                                              # all 16 runs hold
./run.sh TransitionGroup
cd repro && npm run install:all && npm test
```

# Changelog

## Unreleased

- `RefObject(name)` lets `Host` and `KeyedHost` take a `useRef` object ref
  (`<div ref={ref}>`), as well as `ForwardedRef(props)` and `NoRef`. Attach
  writes the element's node `[path |-> ..., gen |-> ...]` (preserved across
  StrictMode replay and Suspense/Activity reshow, changed on remount or rekey)
  and detach writes `NoInstance`. Switching an unkeyed `Host` between a ref
  callback and a ref object fails the check. A model that defines its own
  `RefObject` has to rename it.
- `EventsAfterPassive(element)` around `RootElement` holds discrete events
  (`Dispatch`, `SubmitForm`, and `Discrete(result)` in `Env`) until pending
  passive effects flush, while still allowing continuous events and plain `Env`
  steps in the gap. By default, discrete and continuous events stay faithful to
  React 18 and 19 and may run between a non-sync commit and its passive effects.
  Continuous events added with `WithContinuousEvents(output, events)` run at
  `ContinuousEventPriority` (`"default"` lane) via `DispatchContinuous`. A
  model that defines its own `EventsAfterPassive`, `WithContinuousEvents`,
  `ContinuousEventsOf` or `DispatchContinuous` has to rename it.
- A class component now reads its current `this.props`, `this.state`, and
  `this.context` (or the last committed values after unmount) in its `Task`s,
  listeners, and ref callbacks, matching React.
- The render after an error renders every pending lane, as React does: a
  transition that waits beside a sync render that throws is part of the retry,
  so it can remove the component that threw
  ([#119](https://github.com/soasme/React.tla/issues/119)).
- Conformance: a scenario can start with an `early` step, taken right after the
  first commit, before React flushes its passive effects. Two scenarios check
  that StrictMode's replay comes before such a step in React 18 when the tree
  has no passive effect, and after it when it has one and in React 19. The
  model already did this; `EventReady` is now visible to models that extend
  `React`, so a model that defines its own `EventReady` has to rename it.
- A child that its parent renders again, or a `Memo` child that bails out, no
  longer renders when a later `setState` sets the value it already has, as in
  React 18.3.1 and 19.3.1.
- `Rerender(updates)` and `Self`: a function component can set state during
  render (derived state from props) using `Set`, `Update`, or `Reduce` on its
  own state hooks, re-running immediately up to 25 times before throwing.
  Function components now keep per-hook update queues, so skipping a lower
  priority update on one hook no longer rebases other hooks' state. A model
  that defines its own `Self` has to rename it.

## 0.5.0

What you can check now that 0.4.0 could not:

- Time and order: timers and `Elapse`, microtasks, tasks with outcomes, shared
  promises, tasks that keep their order or wait for React to be quiet, and
  `BroadcastChannel` messages.
- Reading state: a render can read a ref, and invariants can read refs, events
  and listeners. `Apply` can read the live world and refs, and `getSnapshot`
  can read refs.
- Identity: an element that a prop holds, props that are new in every render,
  and keys, which are checked for duplicates.
- Suspense and server rendering: named promises, Suspense in server rendering,
  selective hydration and streaming in any order.
- Events: DOM events in order, listeners on a node, pointer and focus
  transitions, class `setState` callbacks and `contextType`, and `findDOMNode`.
- The benchmark: eight buggy components and their fixes to measure the
  `react-tla` skill, in `tests/skill-eval`.

- A component that writes an element equal to one of its props renders it again
  when only that component renders, as in React: an element that a prop holds
  says which component made it. `PropsOf(p)` shows that `owner`, so an
  invariant that compares it with an element written again has to change.
- `Unmount` does not come between the steps of a `DomEvents` sequence.
- A component that renders an element it got as a prop does not render it again
  when only that component renders, as in React. A model that relied on the
  render has to change.
- `FreshProps(fields, props)` gives props a new value in every render of the owner, so
  `!==` in `componentDidUpdate` or `shouldComponentUpdate` sees a change and
  `Memo` does not bail out. A model that defines its own `FreshProps` has to rename it.
- Invariants can read a ref with `RefOf(p, name, initial)`. A model that
  defines its own `RefOf` has to rename it.
- A render can read a ref: `InitState` returns `WithReads(state, reads)`. A
  model that defines its own `WithReads` has to rename it.
- A `setState` to the value a component already has still asks for no render,
  but React keeps it queued: a later render of a lower priority skips it and is
  followed by one more. StrictMode's replay of a layout effect on React 19 is
  such a render.
- With `ReactMajor = 18`, StrictMode's replay after a commit with no passive
  effect and no deletion makes urgent updates, as React does.
- Two siblings with the same key now fail the check with a message. Before, the
  model kept one instance for both and checked something React does not do.
- A Suspense fallback and its content may use the same key; before, the model
  took the two for one instance.
- `KeyedHost(key, ref, children)`: a DOM element with a `key`. A changed key
  replaces the node, so its ref callback is detached and attached again. A
  model that defines its own `KeyedHost` has to rename it.
- `Microtask(name, arg)` is `queueMicrotask`: it runs after React's synchronous
  work and before anything else. A model that defines its own `Microtask` or
  `IsMicrotask` has to rename it.
- `WhenQuiescent(task)` finishes only when React has nothing left to do, and
  `InOrder(task)` keeps the tasks of one name in order. A model that defines
  its own `WhenQuiescent` or `InOrder` has to rename it.
- Time: `Timer(name, arg, delay)` is a task that finishes when it is due, in
  due order, and `Late` lets it slip. The new step `Elapse` passes time, and
  `WithClock` counts it in the variable `clock`. A model that defines its own
  `Timer`, `Late`, `IsTimer`, `Elapse`, `WithClock` or `clock` has to rename
  it, and a model with its own `Next` needs `Elapse` to use timers.
- `CancelNamed` gives up an instance's tasks by name, whatever their `arg`.
- `WithOutcomes(task, outcomes)` and `Settles(name, arg)` let one task finish
  with any outcome in a non-empty set (`"ok"` or `"error"` for `Settles`); `Do`
  gets `<<"task", name, arg, outcome>>`. A model that defines its own
  `WithOutcomes` or `Settles` has to rename it.
- `Shared(task)` remembers a task's settled outcome in the new variable
  `settled`, and `Await(name, arg)` waits for it (or runs at once as a
  microtask if already settled) with the awaiting instance's `ctx`; cancelling
  a `Shared` task silences only that caller's continuation so other awaiters
  still settle, while cancelling a `Shared(Timer)` clears the timer
  (`clearTimeout`) so awaiters stay pending. A model
  that defines its own `Shared`, `IsShared`, `Await`, `IsAwait` or `settled`
  has to rename it.
- `ListenWith(ctx.self, name, arg)` and `UnlistenWith(ctx.self, name, arg)` let
  one instance hold and remove several listeners for the same event (delivered
  as `<<"event", name, arg>>`), `Listeners(name)` and `ListenersOf(p)` inspect
  attached listeners in invariants, and `Env` can act (including firing leaked
  listeners) after root unmount. A model that defines its own `ListenWith`,
  `UnlistenWith`, `Listeners` or `ListenersOf` has to rename it.
- Repeated `Set` updates to the same hook in the same lane now overwrite in
  place in the pending queue when no later update touches that hook, keeping
  models with transitions finite when an event fires again before the
  transition renders (#120).
- `PerInstance(UseSyncExternalStore(name, deps))` passes `[self |-> self, props
  |-> props]` to `Apply`, and `UseSelf(name)` exposes the instance's `ctx.self`
  as `state.name` in `Render` so per-instance stores need no parent `gen` prop
  (#108). A model that defines its own `PerInstance` or `UseSelf` has to rename
  it.
- `WithWorld(update)` passes `[arg |-> arg, world |-> world]` to `Apply` when
  React runs an `Update` or `Reduce`, so a reducer can read the live `world`
  at render time (and an eager `Update` on an empty queue reuses its
  dispatch-time value, #52). A model that defines its own `WithWorld` has to
  rename it.
- `SuspendOn(name, arg)` lets a suspended render name the promise its Suspense
  boundary waits on, and `Resolve(name, arg)` marks a promise settled in
  `settled` from `Env` or `Do` alongside `Shared` tasks (#53). A boundary
  waiting on a named promise retries only once that promise settles, and a
  transition suspended on `SuspendOn` stays blocked across unrelated `Env`
  changes until it settles. Plain `Suspend` keeps its previous behavior. A
  model that defines its own `SuspendOn` or `Resolve` has to rename it.
- `WithCallback(update, id)` models `this.setState(next, callback)` on class
  components: `Do` gets `<<"setStateCallback", id>>` in the commit that applies
  the update, in FIFO order right after `componentDidUpdate` (and even when
  `shouldComponentUpdate` returns `FALSE`, #66). Passing `WithCallback` to a
  function component fails the check. A model that defines its own
  `WithCallback` has to rename it.
- `WithContext(state, context, default)` models `static contextType` on class
  components: `state.context` in `Render` and live `ctx.context` in `Do`,
  without changing `this.props` or adding `"context"` to `this.state` (#67).
  Context changes re-render through `Memo` and bypass `shouldComponentUpdate`.
  Passing `WithContext` to a function component (or a class with a `"context"`
  state field) fails the check. A model that defines its own `WithContext` has
  to rename it.
- `EventsWhenQuiescent(element)` around `RootElement` offers handler events,
  form submits and `Env` steps only when React is `Quiescent`, disables
  mid-transition `Tear`, and composes with `WithClock`, `WithTasks` and
  `Hydrate` in any order (#87). A model that defines its own
  `EventsWhenQuiescent` has to rename it.
- `ctx.parent` and `ctx.root` name the nearest enclosing user component (or
  `NoInstance` at the root) and the outermost user component in `Do`, including
  during the first commit's layout effects and ref callbacks when `Instances`
  is still empty (#113).
- `WithRefs(UseSyncExternalStore(name, deps))` passes `[self, props, refs,
  inRender]` to `Apply` so `getSnapshot` can read the instance's refs with
  `ReadRef` and tell a render (`inRender = TRUE`) from notifications, subscribe
  setup and the consistency check before a transition commits (`inRender =
  FALSE`). `DoRender` now runs that consistency check before committing a
  transition render even when `world` did not change mid-render (#70). A model
  that defines its own `WithRefs` has to rename it.
- `WithEvents(output, fn)` lets a component offer events computed from
  `Apply(fn, world, ctx)` against the current `world` and live `ctx` (including
  `refs`) without waiting for a render, and `EventsOf(p)` returns the events
  currently offered by the visible instance at `p` (#91). A model that defines
  its own `WithEvents` or `EventsOf` has to rename it.
- `UseWorld(name)` in `WithHooks` captures `Apply(name, world, arg)` during
  render (against the same `world` `Render` sees) into `state.name` and
  `ctx.state.name` without subscribing to world changes, composing with
  `PerInstance` and `WithRefs` (#101). Copy it into a ref with
  `EveryRender(LayoutEffect(..))` and `SetRef` for `useEventCallback` or
  `useLatest`. A model that defines its own `UseWorld` has to rename it.
- `ListenOn(self, node, name)`, `UnlistenOn(self, node, name)` and
  `DispatchEventOn(node, name)` scope custom DOM event listeners and
  synchronous dispatch to a target `node`, and `ListenersOn(node, name)`
  returns the attached listeners for `(node, name)` in registration order
  (#114). A model that defines its own `ListenOn`, `UnlistenOn`,
  `DispatchEventOn` or `ListenersOn` has to rename it.
- `PostMessage(channel, to, message)` and `IsMessage(task)` model a
  `BroadcastChannel` between instances: messages are delivered later, FIFO per
  `(channel, sender, receiver)`, as `<<"message", channel, message>>` with the
  receiving instance's `ctx`, live `refs`, and `Cancel` / `CancelNamed` scope,
  and dropped silently if `to` is no longer mounted (#115). A model that
  defines its own `PostMessage` or `IsMessage` has to rename it.
- `DomEvents(steps)` and `DomEvent(to, event)` make the browser dispatch
  handler events in order, each in its own task and after the render and
  effects of the one before, with no other task, event, `Env` step or time in
  between (#92). A model that defines its own `DomEvents`, `DomEvent` or
  `IsDomEvents` has to rename it.
- `ctx.dom`, `FindDOMNode(ctx)` and `RemovedIn(major, api, value)` model a
  component's first mounted DOM node (and the exact `$host` node during
  `RefCallback` setup, or `NoInstance` on cleanup) and fail the check when an
  API removed in `ReactMajor >= major` is called (#69). A model that defines
  its own `FindDOMNode` or `RemovedIn` has to rename it.
- New module `modules/ReactDOM.tla` (`NoTarget`, `InitDom`, `PointerUpdates`,
  `PointerMove`, `PointerLeave`, `FocusMove`, `DomPrune`, `PointerTransitions`,
  `FocusTransitions`) and `SetWorld(patch)` in `ReactElements.tla` /
  `ReactCommit.tla` model browser pointer and focus transitions for `Env` in
  order (`mouseleave -> mouseenter -> mousemove`, and `blur` with
  `activeElement = NoTarget` before `focus`), skipping leave/blur on unmounted
  elements (#131). A model that defines its own `SetWorld` or any of those
  `ReactDOM` names has to rename it.
- Suspense in server rendering, selective hydration, and streaming SSR with
  `StreamHydrate(serverWorld, streamWorld, element)` and
  `StreamBoundary(path, serverWorld)` (#61). `<Suspense>` boundaries render
  content or fallback HTML on the server, hydrate selectively (isolating
  mismatches and keeping server HTML if a ready boundary suspends on the
  client), and stream in any order under `StreamHydrate`. Suspending outside
  `<Suspense>` during server rendering fails the check with a message. A model
  that defines its own `StreamHydrate` or `StreamBoundary` has to rename it.

## 0.4.0

- `WithTasks` starts tasks before the first render, as a store created at
  module level does. A model that defines its own `WithTasks` has to
  rename it.
- `Discrete` gives the updates of an `Env` result the priority of a discrete
  event. A model that defines its own `Discrete` has to rename it.
- Model events of the world with `Listen`, `Unlisten` and `DispatchEvent`: a listener on
  window, an observer's callback. A model that defines its own `Listen`,
  `Unlisten`, `DispatchEvent` or `eventListeners` has to rename it.
- An `Env` result can start tasks and write refs. Before, both were dropped, so
  a model whose `Env` returns tasks now runs them. They belong to the world:
  `Do` gets `<<"task", name, arg>>` with the type `"$world"`. A model that
  defines its own `Happen` has to rename it.
- Add `NoInstance`, for a field of `world` or state that holds a `ctx.self`
  later (#129). A model that defines its own `NoInstance` has to rename it.
- Fix: a boolean, string or record update left queued no longer stops the check
  when a store changes or a deferred value lags (#42).
- Fix: `Cancel` no longer compares the `arg` of a task with that of a task of
  another name, so tasks of different names may have `arg`s of different kinds
  (#125).
- Fix: under Manyan 0.38.0, `.field` on the state of a class or of a component
  with `WithHooks`, or on props with a ref, could stop the check with "select
  field from a non-record value" (#68).
- CI checks the models of `examples/ahooks`, `examples/jotai` and `examples/swr`
  too, and fails for a `.cfg` under `examples/` that `tlasm.json` does not list.
- Model `useInsertionEffect` with `InsertionEffect`.
- Model React 19.2's `useEffectEvent` with `UseEffectEvent` and `EffectEventCtx`.
- Model `flushSync` with `FlushSync`. `React` has a new variable, `resume`, for a
  model with its own next-state actions to leave `UNCHANGED`.
- Fix: when Suspense shows its content again, the fallback's cleanups run before
  those of what was removed from the content.

## 0.3.0

- Run the subscribe and unsubscribe of a `useSyncExternalStore` store in `Do`,
  in hook order among the effects, with `StoreSubscription`. A model that
  defines its own `StoreSubscription` has to rename it.
- Fix: render the owner of `useActionState` again when it dispatches while an
  action is running.
- Update the `react-tla` skill's reference and not-modelled list for 0.3.0.
- Model `useId` with `UseId`.
- Model `createPortal` with `Portal`.
- Model React 19's `<Activity>` with `Activity`. A model that defines its own
  `Activity` has to rename it.
- Fix: under StrictMode, React 19 replays children added to Suspense content
  that stays shown one at a time.
- Model form actions with `Form`, and `useFormStatus` with `UseFormStatus`.
- List the bugs found in real projects in `docs/bugs-found`, with the models in `examples`.
- Model `forwardRef` and `useImperativeHandle` with `WithRef`, `ImperativeHandle` and `Invoke`.
- Add the `react-tla` agent skill, so that an agent can model-check your component.

## 0.2.0

- Model `useReducer` with `Reduce`.
- Model `useSyncExternalStore` with `UseSyncExternalStore`, and tearing while a transition renders.
- Model `useDeferredValue` with `UseDeferredValue` and `UseDeferredValueFrom`.
- Model `useTransition` and `isPending` with `StartTransition`.
- Model actions: async transitions, and on React 19 `useOptimistic` and `useActionState`.
- Model class components with `ClassState`.
- Model error boundaries with `Throw`.
- Model server rendering and hydration with `Hydrate` and `Text`.
- Fix: TLC ran out of stack over a long run of effects.
- Tested with Manyan 0.38.0.
- Model context with `Provider` and `UseContext`.
- Model `useMemo` with `WithHooks` and `UseMemo`.
- Model `useRef` and ref callbacks with `SetRef`, `ReadRef`, `Host` and `RefCallback`.

## 0.1.1

- Fix: an update outside a Suspense boundary no longer renders the content behind its fallback again.
- Fix: under StrictMode, React 19 replays each new subtree's effects on its own.

## 0.1.0

- TLA+ modules that model React 18 and 19, checked against real React, to install with tlasm.

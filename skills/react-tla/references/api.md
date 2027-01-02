# The React module

A model is a module that `EXTENDS React` and a `.cfg` that gives each constant
a value. The full reference is "Describe your component" in the README of the
installed version
(`https://raw.githubusercontent.com/soasme/React.tla/<tag>/README.md`), and the
comments in `tlasm_modules/ReactElements.tla` say what each operator does. Read
them for anything this page only names.

## Constants

| constant | what to give it |
|---|---|
| `ReactMajor`, `StrictMode`, `Trace` | `18` or `19`, `TRUE`/`FALSE`, `TRUE` to record `log` |
| `RootElement` | `Element(type, props)`, `Hydrate(serverWorld, element)` or `StreamHydrate(serverWorld, streamWorld, element)`; `WithTasks(tasks, ..)`, `WithClock(max, ..)`, `EventsAfterPassive(..)` or `EventsWhenQuiescent(..)` around it in any order |
| `InitialWorld` | everything outside React |
| `Render(type, props, state, world)` | `Output(children, effects, events)`, `WithEvents(output, fn)`, `WithContinuousEvents(output, events)`, `Suspend`, `SuspendOn(name, arg)`, `Throw` or `Rerender(updates)` |
| `InitState(type, props)` | a record, a field for each state hook |
| `Do(type, action, ctx, world)` | effects, cleanups, handlers, finished tasks |
| `Apply(fn, value, arg)` | updaters, reducers, memos, snapshots; `NoUpdaters` if none |
| `Env(world)` | a set of `Result`s the world can produce by itself; `NoEnv` if none. Their tasks belong to the world: `Do` gets them with type `"$world"` |

One `Render`, `InitState` and `Do` serve every component, so branch on `type`.

`action` is `<<"setup", id>>`, `<<"cleanup", id>>`, `<<"event", name>>`,
`<<"task", name, arg>>`, `<<"setStateCallback", id>>` (or `<<"flushed", then>>`). `ctx` has `self`, `parent`, `root`, `props` and `state`, those of the
render that made the closure (for a class component, its current `this.props`,
`this.state` and `this.context`, or the last committed ones after unmount).
`world`, read through the last argument, is always current.

## From React to the model

| React | model |
|---|---|
| `useState`, `useReducer` | a field of `InitState`; `Set`, `Update`, `Reduce`, `WithWorld` |
| setting state during render (derived state) | `Rerender(updates)` from `Render` with `Self` (or `UseSelf`); up to 25 re-renders, per-hook queues |
| `useEffect`, `useLayoutEffect` | `PassiveEffect(id, deps)`, `LayoutEffect(id, deps)`, `EveryRender(effect)` |
| `useInsertionEffect` | `InsertionEffect(id, deps)`, among the effects; its `Do` can only `SetRef` |
| `useEffectEvent`, React 19.2 | `UseEffectEvent` among the effects; its body, where `Do` calls it, reads `EffectEventCtx(ctx).props` and `.state` |
| a discrete event handler (`click`, `submit`, `keydown`) | a name in `events`, or `WithEvents(output, fn)` when offered by the current `world`; `<<"event", name>>`. May fire between a non-sync commit and its passive effects unless `RootElement` is wrapped in `EventsAfterPassive` |
| a continuous event handler (`mousemove`, `pointermove`, `scroll`) | `WithContinuousEvents(output, events)`; `<<"event", name>>`. Runs in the `"default"` lane and may fire between a non-sync commit and its passive effects even under `EventsAfterPassive` |
| `flushSync(fn)`, in a handler or a task | `FlushSync(result of fn, then)`; the rest of the handler runs on `<<"flushed", then>>` |
| `await`, `.then` | `Task(name, arg)`; the rest runs on `<<"task", name, arg>>` |
| `setTimeout`, `setInterval` | `Timer(name, arg, delay)`, run in the order due; `Late(timer, n)` for a background tab. The rest runs on `<<"task", name, arg>>` |
| `clearTimeout` | `CancelNamed(result, {name})` |
| `Date.now()` | `WithClock(max, element)` as `RootElement`, and the variable `clock` |
| `queueMicrotask`, `.then` of a resolved promise | `Microtask(name, arg)` |
| answers that arrive in order; work that never overtakes React | `InOrder(task)`, `WhenQuiescent(task)` |
| `BroadcastChannel` message to another instance | `PostMessage(channel, to, message)`; delivered FIFO per `(channel, sender, receiver)` as `<<"message", channel, message>>` with the receiver's `ctx` and live `refs` |
| a fetch or promise that can resolve or reject | `Settles(name, arg)`, `WithOutcomes(task, outcomes)`; `Do` gets `<<"task", name, arg, outcome>>` |
| a shared promise awaited again later | `Shared(task)`, `Await(name, arg)`; runs as a microtask with the settled outcome |
| Suspense waiting on a named promise | `SuspendOn(name, arg)` in `Render`; settled by `Shared` or `Resolve(name, arg)` in `Result.updates` |
| ignore flag or `AbortController` in a cleanup | `Cancel(result, {Task(name, arg)})` |
| `addEventListener` on `window`, a node, or an observer's callback | `Listen(ctx.self, name)`, `Unlisten(ctx.self, name)`, `ListenWith(ctx.self, name, arg)`, `UnlistenWith(ctx.self, name, arg)`, `ListenOn(ctx.self, node, name)`, `UnlistenOn(ctx.self, node, name)` among the updates of setup, cleanup, handler or timer; `Do` gets `<<"event", name>>` or `<<"event", name, arg>>` |
| the browser or your code dispatching it | `DispatchEvent(name)` or `DispatchEventOn(node, name)` among the updates of an `Env` result, or of any `Result` |
| several DOM events dispatched in order, each in its own task | `DomEvents(<<DomEvent(to, event), ...>>)` among the tasks of an `Env` result; each handler runs after the render and effects of the one before, and no other task, event or `Env` step comes in between |
| browser pointer and focus transitions for `Env` | `EXTENDS React, ReactDOM`: `InitDom`, `NoTarget`, `PointerMove`, `PointerLeave`, `FocusMove`, `DomPrune`, `PointerTransitions`, `FocusTransitions` (`SetWorld` patches `world` between events) |
| a discrete native event (`click`, `mouseup`, `touchend`) behind an `Env` result | `Discrete(result)` |
| `useRef` | `SetRef`, `ReadRef(ctx, name, initial)` |
| `findDOMNode`, removed APIs | `ctx.dom` (mounted DOM node `[path, gen]` or `NoInstance`; exact `$host` node in `RefCallback`), `FindDOMNode(ctx)`, `RemovedIn(major, api, value)` |
| `forwardRef`, `useImperativeHandle` | `WithRef(element, ref)`, `ImperativeHandle(id, ForwardedRef(props), deps)`, `Invoke(handle, method, arg)` |
| `useMemo`, `useContext`, `useSyncExternalStore`, `useDeferredValue`, `useOptimistic`, `useId`, `useFormStatus` | `WithHooks(state, <<UseMemo(..), UseContext(..), UseId(..), UseSelf(..), UseWorld(..), PerInstance(UseSyncExternalStore(..)), WithRefs(UseSyncExternalStore(..)), ..>>)` |
| a `subscribe` of `useSyncExternalStore` that does something | also `StoreSubscription(name)` among the effects, where the hook is called; `<<"setup", name>>`, `<<"cleanup", name>>` |
| `useTransition`, `startTransition`, async actions | `StartTransition`, `Transition`, `Action` |
| `useActionState` | `DispatchAction` |
| `<form action={...}>`, React 19 | `Form(name, children)` |
| children, keys, `React.memo`, `false` | `Element`, `KeyedElement`, `Memo`, `Hole` |
| a prop that is a new object or function in every render of its owner | `FreshProps(fields, props)` |
| `<Context.Provider>`, `<Suspense>`, a DOM ref | `Provider`, `Suspense`, `Host(RefCallback(id, deps), children)`, `Host(RefObject(name), children)`, `Host(ForwardedRef(props), children)`, `Host(NoRef, children)`, `KeyedHost(key, ref, children)` |
| `createPortal` | `Portal(key, children)` |
| `<Activity mode={mode}>`, React 19 | `Activity(mode, children)` |
| a class, an error boundary | `ClassState(state, methods)`, `WithCallback(update, id)` for `this.setState(next, cb)`, `WithContext(state, context, default)` for `contextType` |

Siblings need different keys: two with one key fail the check.

`Do` returns `Nothing(world)`, `Result(world, updates, tasks)` or
`Cancel(result, tasks)`. Tasks of one name take `arg`s of one kind, and so do
the tasks of one `Cancel` set: TLC cannot compare a number with a tuple. Listeners
of one `name` likewise take `node`s of one kind (do not mix `ctx.self` with a
string or integer id). Nor
can it compare a string with a record, so each field of `world` and of a state
keeps values of one kind; a field for a `ctx.self` starts as `NoInstance`.

## Refs read during render

`InitState` returns `WithReads(state, [name |-> initial])`. `state.name` is then
`ref.current` as the render read it, and `ctx.state.name` keeps it for that
render's closures.

## For invariants

`Quiescent` (React has nothing left to do), `tasks` (work in flight), `world`,
`log`, `Instances(type)`, `StateOf(p)`, `PropsOf(p)`,
`RefOf(p, name, initial)` (the ref as `ReadRef` would give it now),
`EventsOf(p)` (the events currently offered by the instance at `p`),
`Listeners(name)` (attached listeners for `name` in registration order),
`ListenersOn(node, name)` (attached listeners for `(node, name)` in registration order),
`ListenersOf(p)` (attached listeners for the instance at `p`). State at a step where
React still has updates to apply is not on screen yet, so guard what the screen
shows with `Quiescent`. `Bounded(maxMounts, maxTasks)` is for `CONSTRAINT`.

## Examples

In the repository, at the installed tag:
`https://github.com/soasme/React.tla/tree/<tag>/examples`, and the Quick start
in the README.

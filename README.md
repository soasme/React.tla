# React.tla

TLA+ modules that model how React renders, commits and runs effects. Use them
to model check your own components for bugs that depend on timing, such as
stale responses, missed store updates, effects that are not cleaned up and
updates lost to an old closure.

A test suite compares the models with real React. React.tla is pre-1.0 and its API
can change.

## Supported React versions

| React | `ReactMajor` |
|---|---|
| 18.3.1 | `18` |
| 19.3.1 | `19` |

Other patch and minor releases of 18 and 19 are not tested.

## Getting started

The repository includes an [agent skill](https://agentskills.io). Install it with
`npx skills add soasme/React.tla`, or in Claude Code with
`/plugin marketplace add soasme/React.tla` and then
`/plugin install react-tla@react-tla`.

Then paste this into your agent, with your component's name:

```
Install the React.tla skill from github.com/soasme/React.tla and use it to model-check <my component>.
```

The agent installs what it needs, writes the model, says what it checks, and
explains any counterexample in terms of your code. The sections below do the
same by hand.

## Install

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38+ and `git`. Run this in
your project's directory:

```sh
manyan -add https://github.com/soasme/React.tla
```

For TLC, add `-DTLA-Library=tlasm_modules` to the `java` command.

## Quick start

This component mounts and unmounts a child, and the child's effect counts
itself in and out:

```js
function App() {
  const [open, setOpen] = useState(false);
  return (
    <>
      <button onClick={() => setOpen(!open)}>toggle</button>
      {open && <Child />}
    </>
  );
}

function Child() {
  useEffect(() => {
    subscribe();
    return unsubscribe;
  }, []);
  return null;
}
```

After installing, save this as `Toggle.tla`:

```tla
---- MODULE Toggle ----
EXTENDS React, FiniteSets

App == Element("App", NoProps)
World == [live |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Child", NoProps) ELSE Hole>>,
                <<>>,
                {"toggle"})
    ELSE Output(<<>>, <<PassiveEffect("count", <<>>)>>, {})

Hooks(type, props) == IF type = "App" THEN [open |-> FALSE] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           Result(w, <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      [] action = <<"setup", "count">> -> Nothing([w EXCEPT !.live = @ + 1])
      [] action = <<"cleanup", "count">> -> Nothing([w EXCEPT !.live = @ - 1])

OneSubscriptionPerChild ==
    Quiescent => world.live = Cardinality(Instances("Child"))

Small == Bounded(3, 0)
====
```

and this as `Toggle.cfg`:

```
SPECIFICATION Spec
INVARIANT OneSubscriptionPerChild
CONSTRAINT Small
CHECK_DEADLOCK FALSE
CONSTANTS
  ReactMajor = 19
  StrictMode = TRUE
  Trace = FALSE
  RootElement <- App
  InitialWorld <- World
  Render <- View
  InitState <- Hooks
  Do <- Act
  Apply <- NoUpdaters
  Env <- NoEnv
```

`manyan Toggle.tla` finds no error. `Small` stops the search after three
mounts, or the child could come and go for ever.

## A bug it finds

This search box fetches the results of the current query. It is `Search.jsx`:

```js
function Search() {
  const [query, setQuery] = useState(1);
  const [results, setResults] = useState(0);
  useEffect(() => {
    fetchResults(query).then(setResults);
  }, [query]);
  return <button onClick={() => setQuery(query + 1)}>{results}</button>;
}
```

Here it is in TLA+. Save it as `Search.tla`:

```tla
---- MODULE Search ----
EXTENDS React

CONSTANT Fixed

App == Element("Search", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("fetch", <<state.query>>)>>,
           IF state.query < 3 THEN {"next"} ELSE {})

Hooks(type, props) == [query |-> 1, results |-> 0]

Act(type, action, ctx, w) ==
    LET query == ctx.state.query
        response == Task("response", query)
    IN CASE action = <<"event", "next">> ->
              Result(w, <<Set(ctx.self, "query", query + 1)>>, <<>>)
         [] action = <<"setup", "fetch">> ->
              Result(w, <<>>, <<response>>)
         [] action = <<"cleanup", "fetch">> ->
              IF Fixed THEN Cancel(Nothing(w), {response}) ELSE Nothing(w)
         [] action[1] = "task" ->
              Result(w, <<Set(ctx.self, "results", query)>>, <<>>)

ShowsCurrentQuery ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Search") : StateOf(p).results = StateOf(p).query
====
```

and `Search.cfg`:

```
SPECIFICATION Spec
INVARIANT ShowsCurrentQuery
CHECK_DEADLOCK FALSE
CONSTANTS
  ReactMajor = 19
  StrictMode = TRUE
  Trace = TRUE
  RootElement <- App
  InitialWorld <- World
  Render <- View
  InitState <- Hooks
  Do <- Act
  Apply <- NoUpdaters
  Env <- NoEnv
  Fixed = FALSE
```

`manyan Search.tla` reports that `ShowsCurrentQuery` is violated. The user
clicks, the response for the new query arrives, and then a response for the old
query replaces it. `log` in the trace lists each render and effect on the way.

The fix is a cleanup that gives up the old request. Replace the effect with
this one, `Fix.jsx`:

```js
  useEffect(() => {
    let ignore = false;
    fetchResults(query).then((r) => { if (!ignore) setResults(r); });
    return () => { ignore = true; };
  }, [query]);
```

In the model that is `Fixed = TRUE`, and the check passes.

[examples/](examples) has this one and a component that misses a change to a
store between its render and its subscription.

## Bugs found in real projects

[docs/bugs-found](docs/bugs-found/index.md) lists the open-source React projects
modelled with React.tla, and the bugs that were reproduced in them.
[ROADMAP.md](ROADMAP.md) has the plan and the libraries to model next, and
[GOALS.md](GOALS.md) how progress is measured.

## Describe your component

Extend `React` and give a value to each constant in the `.cfg` file.

| constant | what it is |
|---|---|
| `ReactMajor` | `18` or `19` |
| `StrictMode` | `TRUE` for a development build under `<StrictMode>` |
| `Trace` | `TRUE` records renders and effects in `log`; `FALSE` checks fewer states |
| `RootElement` | what `root.render()` gets: `Element(type, props)`, with `Hydrate`, `WithTasks`, `WithClock` or `EventsWhenQuiescent` around it |
| `InitialWorld` | everything outside React: a server, a store |
| `Render(type, props, state, world)` | `Output(children, effects, events)` (or `WithEvents(output, fn)`), `Suspend`, `SuspendOn(name, arg)`, `Throw` or `Rerender(updates)` |
| `InitState(type, props)` | a record with one field for each `useState` and `useReducer`, with `WithHooks` for the other hooks |
| `Do(type, action, ctx, world)` | what an effect, cleanup, handler or finished task does |
| `Apply(fn, value, arg)` | your functional updaters, reducers, memos and snapshots; `NoUpdaters` if none |
| `Env(world)` | changes the world makes by itself; `NoEnv` if none |

`Do` gets an `action` that is `<<"setup", id>>`, `<<"cleanup", id>>`,
`<<"event", name>>` or `<<"task", name, arg>>`, and the `ctx` of the render
that made the closure, with `ctx.self`, `ctx.parent`, `ctx.root`, `ctx.props`
and `ctx.state` (`ctx.parent` names the nearest enclosing user component, or
`NoInstance` at the root, and `ctx.root` names the outermost one, including
during the first commit's layout effects:
[example](examples/ViewportRegister.tla)). So a
handler or a task sees old state exactly when your JavaScript would. `Do`
returns one of these:

| | |
|---|---|
| `Nothing(world)` | only a new world |
| `Result(world, updates, tasks)` | with state updates and asynchronous work to start |
| `Cancel(result, tasks)` | also gives up work in flight |
| `Set(ctx.self, hook, value)` | `setHook(value)` |
| `Update(ctx.self, hook, fn, arg)` | `setHook(old => ...)` |
| `Reduce(ctx.self, hook, reducer, action)` | `dispatch(action)` of `useReducer` |
| `WithWorld(update)` | `Update` or `Reduce` whose `Apply(fn, old, [arg \|-> arg, world \|-> world])` reads the live `world` when React runs it ([example](examples/StoreReducer.tla)) |
| `WithCallback(update, id)` | `this.setState(next, callback)` on a class component; `Do` gets `<<"setStateCallback", id>>` |
| `Transition(update)` | the update, inside `startTransition` |
| `StartTransition(ctx.self, "isPending", updates)` | `startTransition` of `useTransition`; a sequence of updates |
| `Action(name, arg)` | a task that is the rest of an async `startTransition` callback |
| `AddOptimistic(ctx.self, name, reducer, arg)` | `addOptimistic(arg)`; React 19 |
| `DispatchAction(ctx.self, name, "isPending", arg)` | the dispatch of `useActionState`; React 19 |
| `Task(name, arg)` | a fetch or other work that finishes later, in any order |
| `Timer(name, arg, delay)` | `setTimeout`: see [Timers](#timers) |
| `Microtask(name, arg)` | `queueMicrotask`: see [Microtasks](#microtasks) |
| `InOrder(task)`, `WhenQuiescent(task)` | see [The order of tasks](#the-order-of-tasks) |
| `PostMessage(channel, to, message)` | a `BroadcastChannel` message delivered later, FIFO per `(channel, sender, receiver)`, to `to` as `<<"message", channel, message>>` ([example](examples/CrossTabIdle.tla)) |
| `DomEvents(steps)`, `DomEvent(to, event)` | DOM events dispatched one after the other, each in its own task: see [A sequence of DOM events](#a-sequence-of-dom-events) |
| `Settles(name, arg)`, `WithOutcomes(task, outcomes)` | a task that can resolve or reject: see [Tasks that can fail](#tasks-that-can-fail) |
| `Shared(task)`, `Await(name, arg)` | a promise awaited again later: see [Shared promises](#shared-promises) |
| `SuspendOn(name, arg)`, `Resolve(name, arg)` | suspend on a named promise until it settles: see [Shared promises](#shared-promises) |
| `SetRef(ctx.self, name, value)` | `ref.current = value`, listed with the updates |
| `FindDOMNode(ctx)`, `RemovedIn(major, api, value)` | `ReactDOM.findDOMNode(this)` (first mounted DOM node `ctx.dom`, or `NoInstance`), failing the check when `ReactMajor >= major` ([example](examples/TransitionNodeRef.tla)) |
| `Listen(ctx.self, name)`, `Unlisten(ctx.self, name)` | `addEventListener` and `removeEventListener`, listed with the updates |
| `ListenWith(ctx.self, name, arg)`, `UnlistenWith(ctx.self, name, arg)` | same, with an `arg` delivered as `<<"event", name, arg>>` |
| `ListenOn(ctx.self, node, name)`, `UnlistenOn(ctx.self, node, name)` | `node.addEventListener` and `node.removeEventListener` scoped to `node` |
| `DispatchEvent(name)`, `DispatchEventOn(node, name)` | `window.dispatchEvent` or `node.dispatchEvent`, listed with the updates; see [Events of the world](#events-of-the-world) |
| `SetWorld(patch)` | patch selected fields of `world` synchronously between dispatched events in `Result.updates` |
| `PointerMove`, `PointerLeave`, `FocusMove`, `DomPrune` | from `EXTENDS React, ReactDOM`: browser pointer and focus transitions for `Env` in order (`mouseleave -> mouseenter -> mousemove`; `blur` with `activeElement = NoTarget` before `focus`) ([example](examples/HoverFocus.tla)) |

Tasks of one `name` take `arg`s of one kind: TLC cannot compare `1` with
`<<1, "end">>`, and stops with "Attempted to compare". Tasks of different names
may differ, but not within one set given to `Cancel`, where TLC may compare them
all.

Each field of `world` and of a state keeps values of one kind: TLC cannot
compare a string with a record, and stops with "Attempted to check equality".
A field that is to hold a `ctx.self` starts as `NoInstance`, not as `"none"`.

`flushSync` splits a handler in two. `Do` returns `FlushSync(result, then)`
with what happens up to the end of the callback, and after React has rendered
and committed it, with layout and passive effects, `Do` gets
`<<"flushed", then>>` for the rest:

```tla
[] action = <<"event", "open">> ->
     FlushSync(Result(w, <<Set(ctx.self, "open", TRUE)>>, <<>>), "measure")
[] action = <<"flushed", "measure">> ->    \* the ref is attached by now
     Nothing([w EXCEPT !.focused = ReadRef(ctx, "input", NoHandle)])
```

`ctx` is that of the handler, with the old props and state, and the refs and the
world are those of the moment. `then` is any value, and the rest may flush
again. If a render that `flushSync` causes throws and nothing catches it,
React 18 throws out of `flushSync`, so the rest is skipped, and React 19 runs
it. As in React 18, an update pending at a lower priority waits, and React 19
renders it along. Every update in `result` is flushed, also one a task made
before calling `flushSync`, which React 18 would leave for later. An effect or a
lifecycle method cannot flush (React warns), and the check fails there.

`ReadRef(ctx, name, initial)` is `ref.current` for a `useRef(initial)`. It reads
the latest value when the code runs, also in a task that finishes after the
component unmounted.

A function component that reads `ref.current` while it renders names the ref in
`InitState`, with the `useRef` initial value:
`WithReads([open |-> FALSE], [dirty |-> FALSE])`. `Render` sees `state.dirty`,
and that render's effects and handlers keep it in `ctx.state.dirty`. Writing the
ref renders nothing ([an example](examples/refs/DirtyButton.tla)). One gap: after
a write, React may run a `useMemo` that depends on the ref again in a render it
then bails out of, and the model does not.

Elements: `Element`, `KeyedElement`, `Memo`, `Hole` (a `false` child) and
`Suspense(key, fallback, children)`, `Portal(key, children)` and
`Activity(mode, children)`. Effects: `LayoutEffect(id, deps)` and
`PassiveEffect(id, deps)`, where `deps` is a sequence, and `EveryRender(effect)`
for one without a dependency array.

`InsertionEffect(id, deps)` is `useInsertionEffect`. The commit takes one
component at a time, children first: its insertion cleanups and setups, then
its layout cleanups. Refs attach and layout effects are set up after all of
them. StrictMode does not replay it, and Suspense and Activity leave it in place
when they hide the component. React 19 runs a deleted component's insertion
cleanups before its layout cleanups, and React 18 in hook order, and not at all
for one that Suspense was hiding. React warns about a state update from an
insertion effect, and the check fails on one: `Do` may `SetRef`, change the
world and start tasks.

`UseEffectEvent`, listed among the effects, is `useEffectEvent`, React 19.2 and
later. In `Do`, `EffectEventCtx(ctx)` is what the event reads when it is called:
`props` and `state` of the latest committed render, whatever render made the
effect or task that calls it. Write the body of the event there:

```tla
[] action = <<"setup", "connect">> ->
     Nothing([w EXCEPT !.theme = EffectEventCtx(ctx).state.theme])
```

A commit that renders the component updates it before any of its effects and
cleanups run, insertion effects included, and it still works in a task that
finishes after the component is gone. The check fails with a message under
`ReactMajor = 18`.

A library that keeps the latest props in a ref, to give a callback a stable
identity, writes it in one of these effects. Written as
`SetRef(ctx.self, "latest", ctx.props)` in an `EveryRender(InsertionEffect(..))`,
every layout cleanup and setup of that component reads the new value in the
commit. Written in a layout effect, those listed before it read the old one.

`Host(ref, children)` is a DOM element with a ref callback, where `ref` is
`RefCallback(id, deps)` with the `deps` of its `useCallback`, or
`EveryRender(RefCallback(id, <<>>))` for a function written inline. `Do` gets
`<<"setup", id>>` when it attaches and `<<"cleanup", id>>` when it detaches.
For a callback that returns a cleanup, use `RefCallbackWithCleanup`. That is
React 19 only, and the check fails with a message under `ReactMajor = 18`.

`KeyedHost(key, ref, children)` is one with a `key`, a string. A changed key is
a new DOM node: in one commit the old node's ref callback gets its `cleanup`
and the new node's its `setup`, also when it is the same callback.

`DomElement(attrs, children)` is a DOM element with attributes and no ref, such
as `<div aria-selected={x}>`, and `WithAttributes(Host(ref, children), attrs)`
gives them to a `Host`:

```tla
DomElement([option |-> props.k, selected |-> state.selected], <<Text(props.k)>>)
```

In `Do`, `DomNodes(ctx)` is the DOM elements in document order, as the code that
runs would find them: what `querySelectorAll` reads. Each element is

| field | |
|---|---|
| `id` | the same for as long as the node lives; a later node at the same place may have it too |
| `by` | the `self` of the component that rendered it: those with `by = ctx.self` are its `ref.current` |
| `attrs` | its attributes, `[form \|-> name]` for a `Form` |
| `text` | the values of the `Text` below it, in order: `textContent` |
| `hidden` | `Suspense` or `Activity` hides it; it is still in the DOM |
| `up` | the index of the element around it, `0` at the top |

`Closest(nodes, i, Test(_))` is `element.closest`: the index of the `i`-th
element, or of the nearest one around it, that passes, or `0`. The elements of
portals are in other containers and come last.

Layout setups, passive effects and handlers see the DOM of the latest commit. A
layout cleanup or a ref being detached runs while the commit changes it, and
sees it as React has it then: deleted subtrees leave one after another, each
after its own cleanups; attributes change children first; new and moved
elements go in one at a time. For an invariant, `CommittedDom` is the same view
of the committed tree.

What code writes to the DOM itself, such as with `setAttribute`,
`appendChild` or `style`, is not there: keep it in `world`, and clear it when
the node goes, so that a new one starts without it. Nor are the props and state a component
rendered, beyond what is in attributes and text. `text` still has what React
empties while it is hidden. `Render` and insertion effects cannot read the DOM.
An element keeps a ref callback or has none for as long as it lives.

A `useMemo` goes in `InitState`, and its value is a field of the state that
`Render` and `Do` read:

```tla
Hooks(type, props) ==
    WithHooks([items |-> <<>>, query |-> ""], <<UseMemo("shown", <<"items">>)>>)
```

`Apply("shown", state, props)` computes it. The deps are names of state and prop
fields, so a list that misses `query` leaves `shown` stale, as in React. 
For context, `Provider(context, value, children)` is an element, and a consumer
declares `UseContext(name, context, default)` next to its memos.

For a render-time snapshot of `world` without subscribing (such as reading a
state ref in the render body for `useEventCallback` or `useLatest`), declare
`UseWorld(name)` in `WithHooks`: `Apply(name, world, arg)` runs during render
and its value is `state.name` in `Render` and `ctx.state.name` in that render's
effects, handlers and tasks. World changes do not re-render it, and it composes
with `PerInstance` and `WithRefs`. Copy it into a ref with
`EveryRender(LayoutEffect(..))` and `SetRef`
([example](examples/FormikCallback.tla)).

For an external store, declare `UseSyncExternalStore(name, deps)` there too.
`Apply(name, world, props)` is its `getSnapshot`, and `deps` are those of the
`useCallback` around `subscribe`. React does the subscribing, so `Do` is not
called for it. Wrap it in `PerInstance(UseSyncExternalStore(name, deps))` for
a per-instance store such as an observer created in `useState`: `Apply` then
receives `[self |-> self, props |-> props]` instead of `props`. Wrap it in
`WithRefs(UseSyncExternalStore(name, deps))` when `getSnapshot` reads the
instance's refs or distinguishes a render from a later check: `Apply` receives
`[self |-> self, props |-> props, refs |-> refs, inRender |-> inRender]` (read
refs with `ReadRef(arg, refName, initial)`; `inRender` is `TRUE` during render
and `FALSE` on store notifications, subscribe setup and the consistency check
before a transition commits, [example](examples/ValtioTransition.tla)). Declare
`UseSelf(name)` beside it when `Render` also reads that instance's entry from
`world`, keyed by `state.name`. [examples/QueryObserver.tla](examples/QueryObserver.tla)
shows a per-instance observer keyed by `ctx.self`.

When subscribing does something, as a query observer that starts a fetch does,
also list `StoreSubscription(name)` among the effects of `Output`, where the
component calls the hook:

```tla
Output(children,
       <<PassiveEffect("options", <<>>),
         StoreSubscription("result"),   \* useSyncExternalStore is called here
         PassiveEffect("after", <<>>)>>,
       events)
```

`Do` then gets `<<"setup", name>>` to subscribe and `<<"cleanup", name>>` to
unsubscribe, in hook order among the passive effects, with the `deps` of the
`UseSyncExternalStore`, and StrictMode and Activity replay them like effects.
The instance hears a change of the world only between the two. After the setup
React reads the snapshot again, so a change before it is not lost. Wrap it in
`EveryRender` for a `subscribe` written inline. List it in every render.
Without `StoreSubscription` a store works as above: its effect comes before the
others, and every change of its snapshot renders the component.

While a transition renders, the world can change between two components, as an
`Env` result. A component that reads `world` in `Render` can then show another
value than one rendered before it. One that uses a store cannot: React renders
again.

An `Env` result is a `Result` like any other: its updates, its `SetRef`s and its
tasks all happen. It has no component, so its tasks belong to the world. When
one finishes, `Do` gets `<<"task", name, arg>>` with `"$world"` as the type, and
a `ctx` with no `props` or `state`; `Cancel` in an `Env` result gives such tasks
up. An update or a ref names its instance, so keep `ctx.self` in the world for
it.

### Events of the world

A listener that code adds itself, on `window` or an observer, is not in the
`events` of `Output`. Put `Listen(ctx.self, name)` and
`Unlisten(ctx.self, name)` among the updates where the code adds and removes
it, and `DispatchEvent(name)` among those of the `Result` that dispatches the event:
one of `Env`, or any other, as `window.dispatchEvent`.

```tla
Act(type, action, ctx, w) ==
    CASE action = <<"setup", "storage">> ->
           Result(w, <<Listen(ctx.self, "storage")>>, <<>>)
      [] action = <<"cleanup", "storage">> ->
           Result(w, <<Unlisten(ctx.self, "storage")>>, <<>>)
      [] action = <<"event", "storage">> ->
           Result(w, <<Set(ctx.self, "value", w.stored)>>, <<>>)

AnotherTab(w) ==
    IF w.stored = 0 THEN {Result([w EXCEPT !.stored = 1], <<DispatchEvent("storage")>>, <<>>)}
    ELSE {}
```

Each listener's `Do` runs in the order they started to listen, in the step that
dispatches, with no render in between; one removed by a listener before it does
not run. Its `ctx` is the one that listened, so
it sees the props and state of that render, as a closure does; for a handler
that React keeps current, as `useEventListener` does, `SetRef` what it needs in
a layout effect. A listener that is never removed stays after its instance is
gone, as in the browser. The updates get the priority of the code that
dispatches, except that an event that a listener of an `Env` event dispatches
gets the default one. Those of an `Env` result get the default priority, as for
a `storage` event, a timer or a message. Wrap the result in `Discrete` when a
discrete event of the browser causes it, such as `click`, `keydown`,
`mouseup`, `touchend`, `popstate` or `focus`: then they are urgent, and React
renders before anything else happens. A continuous event, such as `mousemove`,
`touchmove` or `scroll`, needs no wrapper: the default priority stands for it.
`resize` is discrete on React 18 and continuous on React 19, so wrap it only
under `ReactMajor = 18`.

### A sequence of DOM events

The browser can dispatch several events one after the other, each in a task of
its own, with nothing else of the browser in between, as it does when a drag
moves from a zone to its child and sends `dragenter` and then `dragleave`. List
`DomEvents(steps)` among the tasks of an `Env` result, with a step
`DomEvent(to, event)` for each: the handler `event` of the instance `to`,
as `Do` gets it in `<<"event", event>>`.

```tla
Enter(w) ==
    Result(w, <<>>, <<DomEvents(<<DomEvent(w.zone, "enter"),
                                  DomEvent(w.zone, "leave")>>)>>)
```

A step is delivered once React has no synchronous work left, so the handler of
the second event sees the state that the render after the first committed, and
its passive effects have run. Until the last step is delivered no other task,
handler event, `Env` step, `Unmount` or time comes in; React's own work and
microtasks still run. Were the root to unmount between two steps, the next event
would find no handler, as in React 18.3.1 and 19.3.1 under jsdom: the model
leaves that out, so unmount before the sequence or after it. A step is dropped
when `to` is gone or does not offer the event at that time. Each event is a discrete one, as `Dispatch` makes it. A continuous
event, such as `dragenter`, is not modelled: React renders its updates with the
default priority, and the next event can come before that render.
The handlers of a model are always on offer, so one that only makes sense after
such an event checks the world for it.

A task that a listener starts belongs to its instance, and `Cancel` in a cleanup
gives it up, unlike one of the `Env` result itself. An event is a name, so keep its details in the world.
When one instance needs several listeners for the same event (such as two
sensors on `keydown`), use `ListenWith(ctx.self, name, arg)` and
`UnlistenWith(ctx.self, name, arg)`: `Do` receives `<<"event", name, arg>>`
with that listener's `ctx`, and `UnlistenWith` removes only the matching `arg`.
Listeners can be added or removed from effects, handlers, or timers, and `Env`
can fire a leaked listener even after the root unmounts. Invariants can read
the attached listeners with `Listeners(name)` (in registration order),
`ListenersOn(node, name)` (for a target `node`), and
`ListenersOf(p)`. [examples/SensorListeners.tla](examples/SensorListeners.tla)
shows a sensor that attaches `pointerup` immediately and `keydown` from a timer,
and [examples/ToastPause.tla](examples/ToastPause.tla) shows `ListenOn`,
`UnlistenOn` and `DispatchEventOn` for custom DOM events on a shared node.
Listeners of one `name` take `node`s of one kind: TLC cannot compare a
`ctx.self` with a string or integer id.
In a real browser React can render between two listeners of a
user's event; the model, like `dispatchEvent`, does not.
`FlushSync` in a listener's `Do`, or in an `Env` result, is not modelled: the
check fails with a message.

### Microtasks

`Microtask(name, arg)` among a `Result`'s tasks is `queueMicrotask(f)`, or
`promise.then(f)` of a promise that is already resolved. `Do` gets
`<<"task", name, arg>>`. Microtasks run in the order queued, once React's
synchronous work is done (the renders of urgent updates and the passive effects
flushed with them), and before any other task, event, render or passive
effects. `Quiescent` is false while one is queued.

Passive effects of a default-priority commit come after its microtasks on React
19. React 18's scheduler often runs them first, so under `ReactMajor = 18` a
model has both orders. [examples/Reattach.tla](examples/Reattach.tla) has a ref
callback that waits for its replacement this way.

A handler's own updates render before its microtasks, as when the handler calls
`setState` before `queueMicrotask`; the other order is not modelled, nor is an
already-scheduled default render that React's scheduler may run right after
passive effects before a microtask queued during them. Updates made
in a microtask have the default priority, as a task's do.

### Timers

`Timer(name, arg, delay)` among a `Result`'s tasks is `setTimeout`: `Do` gets
`<<"task", name, arg>>` once `delay` units of time have passed. Timers run in
the order they are due, and those due together in the order they were set.
`CancelNamed(result, {name, ..})` is `clearTimeout` for each of this instance's
tasks of those names, whatever their `arg`, and `setInterval` is a timer that
sets itself again.

```tla
Act(type, action, ctx, w) ==
    CASE action = <<"setup", "save">> ->
           Result(w, <<>>, <<Timer("save", ctx.state.text, 2)>>)
      [] action = <<"cleanup", "save">> -> CancelNamed(Nothing(w), {"save"})
      [] action[1] = "task" -> Nothing([w EXCEPT !.saved = action[3]])
```

Units are yours, and only their order matters, so keep them small. A step of
`Next`, `Elapse`, lets one unit pass. It does so only while a timer is in
flight, React has nothing left to do, and no timer is due. So a `Timer` of
delay 0, such as a message on its way, is handled before any time passes, and a
timer with a delay never comes between a commit and its passive effects. A
timer that is already due can, as in a browser. `Late(Timer(..), n)` may run up
to `n` units late, as in a background tab.

For `Date.now()`, make `RootElement` `WithClock(max, element)`: the variable
`clock` counts the units passed, and `Do` and invariants can read it. Time
stops at `max`. Without it `clock` stays 0, and timers that set each other
again make a finite model. `WithClock` goes around `WithTasks` and `Hydrate`.
[examples/AutoSave.tla](examples/AutoSave.tla) has a debounce that is missing
its `clearTimeout`.

The time React itself takes to render is not modelled, also in a transition,
and neither is the delay of a Suspense retry. A model with its own `Next` has
to include `Elapse`, or its timers with a delay never run.

### The order of tasks

Tasks finish in any order, also between a commit and its passive effects.
Timers keep their own order (see [Timers](#timers)). Two wrappers restrict the
order further: `InOrder(Task(name, arg))` finishes after every task made with
`InOrder` that has the same name and started earlier (answers on one socket, or
a publication queue like `examples/sonner`). `Timer`s keep their own order (due
time, then set order) independent of non-timer `Task`s, so neither blocks the
other, as in a browser. `WhenQuiescent(task)` finishes only when React has
nothing left to do, for
work that in practice never overtakes React. Both wrappers can be combined in
either order. [examples/Socket.tla](examples/Socket.tla) shows what order rules
out.

A `setTimeout(fn, 0)` made in a layout effect of a default-priority commit can
run before that commit's passive effects (and does on React 19.3.1, and on
18.3.1 when the commit takes over 5 ms), so a `Timer` does not wait by default.
`requestAnimationFrame` has no operator of its own: `Timer(name, arg, 1)` runs
after every timer of delay 0 and after React is done, which is the usual case.

### Tasks that can fail

A fetch can resolve or reject. `Settles(name, arg)` is one task in flight that
finishes with either `<<"task", name, arg, "ok">>` or
`<<"task", name, arg, "error">>`, and `WithOutcomes(task, outcomes)` generalizes
that to any non-empty set of outcomes (`Do` gets
`<<"task", name, arg, outcome>>`). Both compose with `Cancel`, `CancelNamed`,
`InOrder`, `WhenQuiescent`, `Timer`, `Late`, `Microtask`, and `FlushSync`.
Passing an empty set fails the check with a message.
[examples/FetchStatus.tla](examples/FetchStatus.tla) shows a profile load whose
stale request can overwrite the screen unless cancelled.

### Shared promises

`Shared(task)` remembers a task's settled outcome in the variable `settled`, so
later callers can `Await(name, arg)` it. An `Await` waits while a `Shared` task
with the same `(name, arg)` is in flight; once it has settled (or immediately
if it already settled and no new `Shared` task with that `(name, arg)` is
pending), it runs as a microtask delivering the same action (`<<"task", name,
arg, outcome>>` if the shared task had outcomes, or `<<"task", name, arg>>`
otherwise) with the awaiting instance's `ctx`.

Starting a new `Shared` task with the same `(name, arg)` clears any previous
remembered outcome, makes `Await` wait for the new one, and replaces the
outcome when it settles. `Cancel` and `CancelNamed` on a `Shared` task silence
only that caller's continuation while keeping the promise in flight for other
`Await`ers, including across a `StrictMode` cleanup. For a `Shared(Timer)`,
`Cancel` and `CancelNamed` are `clearTimeout`: the timer is dropped so it never
fires and other `Await`ers stay pending. Models without `Shared` keep `settled`
empty.
[examples/SharedFetch.tla](examples/SharedFetch.tla) shows deduplicated views
where a second caller joins the first request through `Await`.

`SuspendOn(name, arg)` names the promise a suspended render waits on, so its
Suspense boundary retries only once `(name, arg)` is in `settled` — either
when a `Shared` task of that name and `arg` finishes, or when a `Result` from
`Do` or `Env` includes `Resolve(name, arg)`. A transition that suspends on
`SuspendOn` also stays blocked until that promise settles or the tree changes.
Plain `Suspend` keeps its existing behavior.
[examples/StalePromise.tla](examples/StalePromise.tla) models a wrapper
promise tied to another store's atom, which leaves a boundary stuck on its
fallback even after the new data is ready.

### Work started before the first render

Code that runs when a module is loaded can start work before anything renders,
as `persist` of an asynchronous storage does. Make `RootElement`
`WithTasks(<<Task("getItem", 0)>>, element)`. Each task can finish before the
first render or at any time after, and `Do` gets it with `"$world"` as the
type. A component learns of the result as it does in React: from the store it
reads, or from a listener (`DispatchEvent` among the updates of the task reaches those
that listen then, and no later one). `WithTasks` goes around `Hydrate`.

`UseDeferredValue(name, of)` is `useDeferredValue` of the state or prop field
`of`. `UseDeferredValueFrom(name, of, initial)` passes `initialValue` too. That
is React 19 only, and the check fails with a message under `ReactMajor = 18`.

### Setting state during render

A function component may return `Rerender(updates)` to derive state from props
during render (the `if (page !== prevPage) { setPrevPage(page); setSelected(0); return null }`
pattern), with `Self` (or `state.me` from `UseSelf`) as the target of `Set`,
`Update`, `Reduce`, or `WithWorld`. React discards that pass's output, applies
`updates` in order to the component's own state hooks, and re-runs `Render`
immediately up to 25 times before throwing (`RE_RENDER_LIMIT`, caught by an
error boundary above or unmounting the root). Render-phase updates are
discarded if a later pass suspends or throws. Function components keep one
update queue per hook, so skipping a transition on one hook does not rebase
other hooks' `baseState` ([example](examples/DerivedSelection.tla)). Classes,
empty sequences, updates targeting another component, non-state updates
(`SetRef`, `AddOptimistic`, `Invoke`), `Transition`, `WithCallback`, and
unknown hook names fail the check with a message.

### Class components

`InitState` returns `this.state` as `ClassState(state, methods)`, where
`methods` names the ones the class defines: `"getDerivedStateFromProps"`,
`"shouldComponentUpdate"`, `"componentDidMount"`, `"componentDidUpdate"` and
`"componentWillUnmount"`. An error boundary also has
`"getDerivedStateFromError"`, and may have `"componentDidCatch"`. `this.setState` is `Set` and `Update`, one for each
field; `WithCallback(update, id)` attaches a callback delivered to `Do` as
`<<"setStateCallback", id>>` in the commit that applies that update, right
after `componentDidUpdate` (and even when `shouldComponentUpdate` returns
`FALSE`, [example](examples/TransitionCallback.tla)). `Do` gets `<<"componentDidMount">>`,
`<<"componentDidUpdate", prevProps, prevState>>` or
`<<"componentWillUnmount">>`, with `this.props` and `this.state` in `ctx`. Wrap
`ClassState` in `WithContext(state, context, default)` for `static contextType`:
the value is `state.context` in `Render` and `ctx.context` in `Do` (live while
mounted), and a change re-renders through `Memo` and bypasses
`shouldComponentUpdate` without changing `this.props`
([example](examples/GroupContext.tla)). The
other two methods go through `Apply`, as
[`ReactElements.tla`](modules/ReactElements.tla) shows.

### Errors

A render that returns `Throw` is a component that throws. The nearest class with
`"getDerivedStateFromError"` above it shows its fallback, after React has tried
the whole render once more, with every lane that is pending: a transition that
waits is part of the retry. With no such class, the whole tree is removed. A
render that throws is not in the log: development React 18 calls the component
twice and production once. Errors thrown by effects, lifecycle methods and
handlers are not modelled. A boundary with only `componentDidCatch`, and a throw
under `Hydrate`, fail the check with a message.

### Server rendering

Make `RootElement` `Hydrate(serverWorld, element)` to render `element` to HTML
on a server that reads `serverWorld`, and then hydrate it in a browser that
reads `InitialWorld`. The log has the server's renders, a `"hydrate"` entry and
the client's commit. External stores give the server's snapshot while
hydrating.

Only `Text(value)` and `Host` elements make up the HTML that is compared. If it
differs outside Suspense, React renders the root again from nothing, the log
gets a `"recoverable"` entry and `Do` gets `<<"recoverableError">>` for the
root, as `onRecoverableError` would. The renders React throws away on the way
differ between development and production, so compare only effects across a
mismatch. The model has one recovery render.

A `<Suspense>` boundary whose content completes on the server hydrates
selectively after the shell commits (and nested boundaries after their parent).
If a boundary's HTML differs, recovery stays isolated to that boundary; if it
suspends on the client while hydrating, it keeps its server HTML without
mounting its fallback and retries once its wait settles. A boundary that
suspends under `Hydrate` (`renderToString`) renders its fallback HTML and
recovers on the client with `"recoverable"`. A component that suspends outside
any `<Suspense>` during server rendering fails the check with a message.

For streaming (`renderToPipeableStream`), make `RootElement`
`StreamHydrate(serverWorld, streamWorld, element)`. Suspended boundaries start
dehydrated showing their server fallback HTML, and `StreamBoundary(path,
serverWorld)` streams any ready boundary's HTML in any order so it can hydrate
while siblings are still streaming.

### Refs to components

`WithRef(element, "r")` gives a component a ref, which it finds as `props.ref`
and may pass on. `ImperativeHandle(id, ForwardedRef(props), deps)` among its
effects is `useImperativeHandle`. In the parent, `ReadRef(ctx, "r", NoHandle)`
is the handle: `Invoke(handle, method, arg)` among the updates calls a method,
and `handle.ctx.state` is what a method that returns a value would read. `Do` in
the child gets `<<"method", id, method, arg>>` with the props and state of the
render that made the handle, so a short dependency array leaves them stale.

On React 18 the component must be wrapped in `forwardRef`; the model does not
check that. A ref forwarded to a DOM element, and a ref to a class instance, are
not modelled.

### Actions

An async `startTransition` callback is `StartTransition` with the updates made
before the `await`, and `Action(name, arg)` among the tasks for the rest. It
works under both majors. React 19 holds every transition back while an action is
in flight, and React 18 does not.

`useOptimistic` and `useActionState` are React 19 only. Under
`ReactMajor = 18` the check fails with a message, as React 18 has neither.
`UseOptimistic(name, of)` shows the state or prop field `of`, changed by
`AddOptimistic` until the transition around it renders. For `useActionState`,
put `name` and `isPending` in `InitState` and call `DispatchAction`. When an
action finishes, `Do` gets `<<"action", name, previous, arg>>` and returns the
next state as `Set(ctx.self, name, next)`.

While an action is in flight, React 19 starts a transition render and gives it
up inside `useTransition` or `useActionState`. The log has none of these
attempts, as for components that call their hooks before anything else.

Values
in TLA+ have no identity. A prop that is a new object or function in every
render of its owner (`threshold={[0, 1]}`, `style={{}}`, an inline callback) goes
through `FreshProps(fields, props)`: the fields it names get a value that differs
from the one the committed instance has, so `!==` in `componentDidUpdate` or
`shouldComponentUpdate` is true and `Memo` does not bail out, as in React. An
owner that does not render keeps them, and only the previous and the next props
tell apart: a value does not differ from one of two renders before
([a test](tests/models/PropIdentity.tla)). A constant prop is written as a
value.

An element that a component gets as a prop and renders (`props.kid`) is the
object its owner made. When only that component renders, the element is the
same: the component below it does not render, and a `FreshProps` of it does not
change. When the owner renders, it is new, as it is through two wrappers that
pass it on. An element the component writes itself is new, also when it equals
one of its props: the model tells them by `owner`, the path of the component
whose render made an element that a prop holds, so `PropsOf(p).kid` is not
`=` to an element you write again. It finds the element among the props of the
component that renders it, and not inside another value such as a list
([a test](tests/models/PassedElements.tla)).

For properties: `Quiescent` (React has no work left), `Instances(type)`,
`StateOf(p)`, `PropsOf(p)`, `RefOf(p, name, initial)` (what `ReadRef` would
give the instance's handler now; [an example](examples/refs/SaveGuard.tla)),
`CommittedDom`, the variables `world`, `tasks` and `log`. A
component that remounts or refetches for ever needs
`CONSTRAINT` with `Bounded(maxMounts, maxTasks)`.

## What is modelled

* Render and commit: layout effects, then passive effects, in React's order for
  mounts, updates, deletions and hidden trees.
* `useState`: queues, functional updates, automatic batching, and the bailout
  when the value does not change. Such an update stays queued as in React: a
  later render of a lower priority skips it and is followed by one more. When
  the parent renders a child again, or a `Memo` child bails out, the child's
  earlier updates no longer count as pending, so setting the value it has does
  not render it.
* `useReducer`: dispatches queue like updates and always render. `Apply` gets
  the old state and the action, so a reducer that reads props or other state is
  not covered.
* Priorities: clicks before other updates, transitions last, and the rebasing of
  their updates.
* Reconciliation by type, position and key; `React.memo`. Two siblings with the
  same key, which React warns about and does not support, fail the check with a
  message. A Suspense fallback and its content may use the same key.
* Context: nested providers, default values, and consumers rendering through
  `React.memo`.
* `useMemo`: recomputed when a dependency changes, twice under StrictMode.
* `createPortal`: `Portal(key, children)`. Effects, context, errors and
  Suspense follow the React tree. The DOM container and events that bubble
  through a portal are not modelled.
* Form actions and `useFormStatus` (React 19): `Form(name, children)`, whose
  submit is `Do(type, <<"submit", name>>, ctx, world)` of the component that
  rendered it, and `UseFormStatus(name)` for `pending`, read as `state.name`.
  An action that awaits lists an `Action` task. The `data`, `method` and
  `action` of the status, the form reset, `onSubmit` and `preventDefault`, and
  an action that rejects are not modelled.
* `<Activity>` (React 19): `Activity(mode, children)`, where `mode` is
  `"visible"` or `"hidden"`. A hidden subtree keeps its state. The commit that
  hides it cleans up its refs, layout effects and passive effects, and it renders
  after all other work, with no effects. Showing it sets them up again, with the
  latest closures. Not modelled, and the check fails with a message: in a hidden
  Activity, Suspense, a component that suspends or throws, `createPortal` and
  `useDeferredValue`; an Activity in content that Suspense hides; and an
  Activity in server rendering. An Activity has no `key`. Forms, actions,
  `useImperativeHandle` and error boundaries inside an Activity, and a store
  that changes while a transition renders around one, are not checked against
  React.
* `useId`: `UseId(name)` in `WithHooks`. Its value can be compared, passed down
  and listed in deps, and it survives hydration. The text of React's string is
  not modelled.
* `useEffect` and `useLayoutEffect`: dependencies, cleanups, when passive
  effects flush.
* `flushSync` in a handler or a task: the synchronous render, its effects, and
  the rest of the handler after it.
* `queueMicrotask`: `Microtask`.
* Timers: `Timer`, the order they run in, late ones, `clearTimeout` and a clock.
* Task ordering: `InOrder(task)` keeps tasks of one name in creation order;
  `WhenQuiescent(task)` waits until React has nothing left to do.
* Event quiescence: `EventsWhenQuiescent(element)` around `RootElement`
  offers handler events, form submits and `Env` steps only when React is
  `Quiescent` and disables mid-transition `Tear`
  ([example](examples/ControlledPick.tla)).
* World-driven events: `WithEvents(output, fn)` offers
  `events \cup Apply(fn, world, ctx)` evaluated against the current `world` and
  live `ctx` (including `refs`) without waiting for a render; invariants can
  read `EventsOf(p)` ([example](examples/DropzoneDrag.tla)).
* Tasks with outcomes: `Settles(name, arg)` and `WithOutcomes(task, outcomes)`
  let one task finish with `"ok"`, `"error"`, or any outcome in a set.
* Shared promises: `Shared(task)` remembers a settled outcome so later callers
  can `Await(name, arg)` it as a microtask. `SuspendOn(name, arg)` lets a
  Suspense boundary wait on a named promise settled by `Shared` or
  `Resolve(name, arg)`.
* `useEffectEvent`: when in a commit an effect event starts to read the new
  render.
* `useInsertionEffect`: its order against layout effects and refs, and that
  hiding and StrictMode leave it alone.
* StrictMode: double render and replayed effects. React 18 replays them in the
  commit itself when nothing in it has a passive effect and nothing is
  deleted, so no event or task comes between; otherwise the replay follows
  the passive effects, and an event or a task can come before it. React 19
  always replays after the commit.
* `useRef`, and ref callbacks on DOM elements, with their cleanups. `Render`
  cannot read a ref.
* `useTransition`: `isPending` is a field of `InitState` that starts `FALSE`.
* Class components: `setState` (and `WithCallback` for its callback),
  `contextType` (`WithContext`), the lifecycle methods for mount, update and
  unmount, `getDerivedStateFromProps` and `shouldComponentUpdate`. Tasks,
  listeners, and ref callbacks owned by a class read its current (or last
  committed, after unmount) `this.props`, `this.state`, and `this.context`
  ([example](examples/ClassObserver.tla)).
* Error boundaries: errors thrown while rendering.
* `forwardRef` and `useImperativeHandle`: when the handle is set and cleared,
  and what its methods close over.
* Server rendering: the server's renders, hydration, mismatches, Suspense
  fallbacks, selective hydration, and streaming with `StreamHydrate` /
  `StreamBoundary`.
* Actions: async transitions, `useOptimistic` and `useActionState`.
* `useDeferredValue`: the lag, the catch-up render and React 19's initial value.
* `useSyncExternalStore`, and tearing while a transition renders. With
  `StoreSubscription`: what `subscribe` and unsubscribe do, their order among
  effects, resubscribing, StrictMode, Suspense (the subscription stays), React
  19's `<Activity>` (hiding unsubscribes), and hydration.
* Suspense: fallbacks, hidden content, transitions that wait.

Where 18 and 19 differ, `ReactMajor` chooses: 19 renders a click's update
together with a pending default one, pre-renders siblings after showing a
fallback, and replays StrictMode effects in another order and on content that
Suspense shows again.

Not modelled: server components, interaction-triggered hydration priority on a
dehydrated boundary, stream abort/error callbacks,
`<SuspenseList>`, and `<Activity>` in server rendering. Of class components,
`forceUpdate`, `getSnapshotBeforeUpdate`, `PureComponent` and refs to an instance are not modelled. The world does not change while React renders inside a Suspense
boundary or retries one. A store that changes and changes back within one
handler renders its subscribers once more in React, and not in the model. When
a store changes under content that Suspense is hiding, React and the model
render the hidden components a different number of times. React compares a
store that calls its listeners with the snapshot it saw last, which after a
render that changed it is the old one until the passive effects get to the hook:
if the store calls them before that, as a `subscribe` that writes to a shared
store does when it subscribes again, React calls the component once more than
the model.

Of `useSyncExternalStore`, a store that changes its snapshot without telling its
listeners is not modelled: every change of the world counts as told, also with
`StoreSubscription`.

## How the models are checked

`tests/conformance/scenarios/` describes small component trees and scripts of
events as JSON. `react.mjs` makes real React components from each file and runs
them on `react-dom` with jsdom. `Scenario.tla` makes a model from the same
file. For each React version,
in development, under StrictMode and in production, the set of logs real React
produces (renders, effects, screens) must equal the set the model allows, under
Manyan and under TLC. CI runs this on every pull request.

```sh
for v in 18.3.1 19.3.1; do npm ci --prefix tests/conformance/react-$v; done
node tests/conformance/run.mjs                      # needs manyan on PATH
node tests/models.mjs                               # the specs tlasm.json lists
npm ci --prefix tests/readme
node tests/readme.mjs                               # tlasm install, README examples
```

The suite covers these scenarios and not every program. If your component
behaves differently in React, please open an issue with the component.

## License

MIT

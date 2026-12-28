# React.tla

TLA+ modules that model how React renders, commits and runs effects, so that
you can model check your own components for bugs that depend on timing: stale
responses, missed store updates, effects that are not cleaned up, updates lost
to an old closure.

The models are checked against real React. React.tla is pre-1.0 and its API
can change.

## Supported React versions

| React | `ReactMajor` |
|---|---|
| 18.3.1 | `18` |
| 19.3.1 | `19` |

Other patch and minor releases of 18 and 19 are not tested.

## Install

With [tlasm](https://github.com/soasme/manyan/blob/main/docs/tlasm.md), the
TLA+ package manager in [Manyan](https://github.com/soasme/manyan), in your
project's directory:

```sh
manyan -add https://github.com/soasme/React.tla
```

This writes the dependency to `tlasm.json`:

```json
{
  "tlasm": 1,
  "dependencies": {
    "React": {
      "git": "https://github.com/soasme/React.tla",
      "version": "^0.1.0"
    }
  }
}
```

and puts the modules in `tlasm_modules/`, where Manyan finds them. For TLC, add
`-DTLA-Library=tlasm_modules`.

## A bug it finds

This search box fetches the results of the current query:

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

Here it is in TLA+, as `Search.tla`:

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

`manyan Search.tla` reports that `ShowsCurrentQuery` is violated: the user
asks twice, the second response arrives, then the first one replaces it. `log`
in the trace lists each render and effect on the way. With `Fixed = TRUE`, the
cleanup gives up the old request, as an `AbortController` or a `let ignore`
flag does, and the check passes.

[examples/](examples) has this one and a component that misses a change to a
store between its render and its subscription.

## Describe your component

Extend `React` and give a value to each constant in the `.cfg` file.

| constant | what it is |
|---|---|
| `ReactMajor` | `18` or `19` |
| `StrictMode` | `TRUE` for a development build under `<StrictMode>` |
| `Trace` | `TRUE` records renders and effects in `log`; `FALSE` checks fewer states |
| `RootElement` | what `root.render()` gets: `Element(type, props)` |
| `InitialWorld` | everything outside React: a server, a store |
| `Render(type, props, state, world)` | `Output(children, effects, events)`, or `Suspend` |
| `InitState(type, props)` | a record with one field for each `useState` |
| `Do(type, action, ctx, world)` | what an effect, cleanup, handler or finished task does |
| `Apply(fn, value, arg)` | your functional updaters; `NoUpdaters` if none |
| `Env(world)` | changes the world makes by itself; `NoEnv` if none |

`Do` gets an `action` that is `<<"setup", id>>`, `<<"cleanup", id>>`,
`<<"event", name>>` or `<<"task", name, arg>>`, and the `ctx` of the render
that made the closure: `ctx.self`, `ctx.props`, `ctx.state`. So a handler or a
task sees old state exactly when your JavaScript would. It returns:

| | |
|---|---|
| `Nothing(world)` | only a new world |
| `Result(world, updates, tasks)` | with state updates and asynchronous work to start |
| `Cancel(result, tasks)` | also gives up work in flight |
| `Set(ctx.self, hook, value)` | `setHook(value)` |
| `Update(ctx.self, hook, fn, arg)` | `setHook(old => ...)` |
| `Transition(update)` | the update, inside `startTransition` |
| `Task(name, arg)` | a fetch or timer that finishes later, in any order |

Elements: `Element`, `KeyedElement`, `Memo`, `Hole` (a `false` child) and
`Suspense(key, fallback, children)`. Effects: `LayoutEffect(id, deps)` and
`PassiveEffect(id, deps)`, where `deps` is a sequence, and `EveryRender(effect)`
for one without a dependency array.

For properties: `Quiescent` (React has no work left), `Instances(type)`,
`StateOf(p)`, `PropsOf(p)`, the variables `world`, `tasks` and `log`. A
component that remounts or refetches for ever needs
`CONSTRAINT` with `Bounded(maxMounts, maxTasks)`.

## What is modelled

* Render and commit: layout effects, then passive effects, in React's order for
  mounts, updates, deletions and hidden trees.
* `useState`: queues, functional updates, automatic batching, and the bailout
  when the value does not change.
* Priorities: clicks before other updates, transitions last, and the rebasing of
  their updates.
* Reconciliation by type, position and key; `React.memo`.
* `useEffect` and `useLayoutEffect`: dependencies, cleanups, when passive
  effects flush.
* StrictMode: double render and replayed effects.
* Suspense: fallbacks, hidden content, transitions that wait.

Where 18 and 19 differ, `ReactMajor` chooses: 19 renders a click's update
together with a pending default one, pre-renders siblings after showing a
fallback, and replays StrictMode effects in another order and on content that
Suspense shows again.

Not modelled: `useReducer`, `useRef` and ref callbacks, context, `useMemo`,
`useSyncExternalStore`, `useDeferredValue`, `useTransition`'s `isPending` (set it
with your own two updates), actions, error boundaries, class components,
server rendering. A transition renders in one step, so a store that changes
while React is part-way through a render (tearing) is not covered.

## How the models are checked

`tests/conformance/scenarios/` describes small component trees and scripts of
events as JSON. The same file makes real React components (`react.mjs`, on
`react-dom` with jsdom) and a model (`Scenario.tla`). For each React version,
in development, under StrictMode and in production, the set of logs real React
produces (renders, effects, screens) must equal the set the model allows, under
Manyan and under TLC. CI runs this on every pull request.

```sh
for v in 18.3.1 19.3.1; do npm ci --prefix tests/conformance/react-$v; done
node tests/conformance/run.mjs                      # needs manyan on PATH
node tests/models.mjs                               # the specs tlasm.json lists
tests/install.sh                                    # install with tlasm
```

A passing suite says the models agree with React on these scenarios, not on
every program. If your component behaves differently in React, that is a bug
here: please open an issue with the component.

## License

MIT

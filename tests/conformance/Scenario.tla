------------------------------ MODULE Scenario ------------------------------
(***************************************************************************)
(* Components and a script of events given as data (S), so that one JSON   *)
(* file describes both a model and the real React components that the     *)
(* harness runs (react.mjs). It prints the log of every finished run.      *)
(***************************************************************************)
EXTENDS React, Json, TLC

CONSTANT S

VARIABLES step, screens

Has(r, f) == f \in DOMAIN r
Opt(r, f, default) == IF Has(r, f) THEN r[f] ELSE default
\* "$world" is the outside: S.world has the `tasks` it starts.
Type(c) == IF c = "$world" THEN S.world ELSE S.components[c]
NoState == [none |-> 0]

\* A name in the scenario is a hook of the component or else a prop.
Value(props, state, name) == IF Has(state, name) THEN state[name] ELSE props[name]

SetOf(seq) == {seq[i] : i \in DOMAIN seq}
ScnWorld == [ready |-> SetOf(Opt(S, "ready", <<>>)), stores |-> Opt(S, "stores", NoState)]
ScnServerWorld == [ready |-> SetOf(Opt(S.server, "ready", <<>>)), stores |-> S.server.stores]
\* server: {"stores": ...} renders on a server with these, then hydrates.
ScnRoot ==
    LET app == Element(S.root, NoProps)
        root == IF ~Has(S, "server") THEN app
                ELSE IF Opt(S.server, "stream", FALSE)
                THEN StreamHydrate(ScnServerWorld, ScnServerWorld, app)
                ELSE Hydrate(ScnServerWorld, app)
    \* startup: the names of tasks of the world in flight at the first render.
    IN IF Has(S, "startup")
       THEN WithTasks([i \in DOMAIN S.startup |-> Task(S.startup[i], 0)], root)
       ELSE root
\* reducers: hook |-> <<reducer, initial>>, a useReducer.
Reducers(c) == Opt(Type(c), "reducers", NoState)
\* memos: <<name, deps, sum>>, a useMemo of the sum of the values named in sum.
\* A memo's name is unique in the scenario.
Memos(c) == Opt(Type(c), "memos", <<>>)
AllMemos == UNION {{Memos(c)[i] : i \in DOMAIN Memos(c)} : c \in DOMAIN S.components}
RECURSIVE Sum(_, _, _)
Sum(names, state, props) ==
    IF names = <<>> THEN 0
    ELSE Value(props, state, Head(names)) + Sum(Tail(names), state, props)

Actions1(c) == Opt(Type(c), "actions", <<>>)

\* refreads: <<field, initial>>, a ref that the render reads.
WithRefReads(c, state) ==
    IF ~Has(Type(c), "refreads") THEN state
    ELSE LET r == Type(c).refreads
         IN WithReads(state, [h \in {r[i][1] : i \in DOMAIN r} |->
                                 r[CHOOSE i \in DOMAIN r : r[i][1] = h][2]])

ScnInitState(c, props) ==
    LET plain == Opt(Type(c), "state", NoState)
                     @@ [h \in DOMAIN Reducers(c) \ {"none"} |-> Reducers(c)[h][2]]
                     \* transitions: the isPending fields of useTransition.
                     \* actions: <<field, isPending, initial>>, a useActionState.
                     @@ [h \in {Actions1(c)[i][1] : i \in DOMAIN Actions1(c)} |->
                            Actions1(c)[CHOOSE i \in DOMAIN Actions1(c) : Actions1(c)[i][1] = h][3]]
                     @@ [h \in {Actions1(c)[i][2] : i \in DOMAIN Actions1(c)} |-> FALSE]
                     @@ [h \in {Opt(Type(c), "transitions", <<>>)[i] :
                                i \in DOMAIN Opt(Type(c), "transitions", <<>>)} |-> FALSE]
        memos == [i \in DOMAIN Memos(c) |-> UseMemo(Memos(c)[i][1], Memos(c)[i][2])]
        uses == Opt(Type(c), "uses", <<>>)
        contexts == [i \in DOMAIN uses |->
                        UseContext(uses[i][1], uses[i][2], S.contexts[uses[i][2]])]
        \* stores: <<field, store, deps>>, a useSyncExternalStore.
        stores == Opt(Type(c), "stores", <<>>)
        external == [i \in DOMAIN stores |->
                        UseSyncExternalStore(stores[i][1], stores[i][3])]
        \* deferred: <<field, of>> or <<field, of, initial>>, a useDeferredValue.
        lag == Opt(Type(c), "deferred", <<>>)
        deferred == [i \in DOMAIN lag |->
                        IF Len(lag[i]) = 3 /\ ReactMajor >= 19
                        THEN UseDeferredValueFrom(lag[i][1], lag[i][2], lag[i][3])
                        ELSE UseDeferredValue(lag[i][1], lag[i][2])]
        \* optimistic: <<field, of>>, a useOptimistic that adds.
        hopes == Opt(Type(c), "optimistic", <<>>)
        optimistic == [i \in DOMAIN hopes |-> UseOptimistic(hopes[i][1], hopes[i][2])]
        \* ids: the names of useId values.
        given == Opt(Type(c), "ids", <<>>)
        ids == [i \in DOMAIN given |-> UseId(given[i])]
        \* statuses: the names of useFormStatus().pending values.
        asked == Opt(Type(c), "statuses", <<>>)
        statuses == [i \in DOMAIN asked |-> UseFormStatus(asked[i])]
        hooks == statuses \o ids \o contexts \o external \o deferred \o optimistic \o memos
        \* class: the lifecycle methods by their short names, "derive" for
        \* getDerivedStateFromProps and "skip" for shouldComponentUpdate.
        short == <<<<"derive", "getDerivedStateFromProps">>,
                   <<"skip", "shouldComponentUpdate">>,
                   <<"didMount", "componentDidMount">>,
                   <<"didUpdate", "componentDidUpdate">>,
                   <<"willUnmount", "componentWillUnmount">>,
                   <<"catch", "getDerivedStateFromError">>,
                   <<"didCatch", "componentDidCatch">>>>
    IN IF Has(Type(c), "class")
       THEN ClassState(plain, {short[i][2] : i \in {j \in DOMAIN short :
                                                      Has(Type(c).class, short[j][1])}})
       ELSE WithRefReads(c, IF hooks = <<>> THEN plain ELSE WithHooks(plain, hooks))

Deps(names, props, state) == [i \in 1..Len(names) |-> Value(props, state, names[i])]

\* The ref callback `id` of component c.
Callback(c, id, props, state) ==
    LET d == Type(c).callbacks[id]
        deps == IF Has(d, "deps") THEN Deps(d.deps, props, state) ELSE <<>>
        \* "returns": the callback returns its cleanup on React 19.
        ref == IF Has(d, "returns") /\ ReactMajor >= 19
               THEN RefCallbackWithCleanup(id, deps) ELSE RefCallback(id, deps)
    IN IF Has(d, "deps") THEN ref ELSE EveryRender(ref)

RECURSIVE ToElement(_, _, _, _)
ToElements(c, seq, props, state) ==
    [i \in 1..Len(seq) |-> ToElement(c, seq[i], props, state)]

ToElement(c, d, props, state) ==
    IF Has(d, "if") /\ Value(props, state, d["if"][1]) # d["if"][2] THEN Hole
    ELSE IF Has(d, "text") THEN Text(Value(props, state, d.text))
    ELSE IF Has(d, "provide") THEN
        Provider(d.provide, Value(props, state, d.value),
                 ToElements(c, d.children, props, state))
    ELSE IF Has(d, "host") THEN
        \* "hostKey": the hook or prop whose value is the key.
        KeyedHost(IF Has(d, "hostKey") THEN ToString(Value(props, state, d.hostKey))
                  ELSE Opt(d, "key", NoKey),
                  Callback(c, d.host, props, state),
                  ToElements(c, Opt(d, "children", <<>>), props, state))
    ELSE IF Has(d, "activity") THEN
        Activity(Value(props, state, d.activity), ToElements(c, d.children, props, state))
    ELSE IF Has(d, "portal") THEN
        Portal(d.portal, ToElements(c, d.children, props, state))
    ELSE IF Has(d, "form") THEN
        Form(d.form, ToElements(c, d.children, props, state))
    ELSE IF Has(d, "suspense") THEN
        Suspense(Opt(d, "key", NoKey), ToElements(c, d.fallback, props, state),
                 ToElements(c, d.suspense, props, state))
    \* "pass": the element that a prop holds, the object its owner made.
    ELSE IF Has(d, "pass") THEN Value(props, state, d.pass)
    ELSE LET given == Opt(d, "props", <<>>)
             \* "elements": <<prop, element>>: props that are new elements made here.
             made == Opt(d, "elements", <<>>)
             mine == IF given = <<>> /\ made = <<>> THEN NoProps
                     ELSE [n \in {given[i][1] : i \in 1..Len(given)} |->
                              LET i == CHOOSE i \in 1..Len(given) : given[i][1] = n
                              IN Value(props, state, given[i][2])]
                          @@ [n \in {made[i][1] : i \in 1..Len(made)} |->
                              LET i == CHOOSE i \in 1..Len(made) : made[i][1] = n
                              IN ToElement(c, made[i][2], props, state)]
             \* "fresh": the props that are a new object in every render of this component.
             props2 == IF Has(d, "fresh")
                       THEN FreshProps({d.fresh[i] : i \in DOMAIN d.fresh}, mine) ELSE mine
             plain == KeyedElement(d.type, Opt(d, "key", NoKey), props2)
             \* "ref": a ref of this component, or "$forward" to pass on its own.
             e == IF ~Has(d, "ref") THEN plain
                  ELSE IF d.ref # "$forward" THEN WithRef(plain, d.ref)
                  ELSE [plain EXCEPT !.props = ("ref" :> ForwardedRef(props)) @@ @]
         IN IF Opt(d, "memo", FALSE) THEN Memo(e) ELSE e

\* keys: ordered alternatives, chosen by the value of a hook or prop.
Children(c, props, state) ==
    LET d == Type(c)
        list == IF Has(d, "by") /\ Value(props, state, d.by) = 1 THEN d.alt
                ELSE Opt(d, "children", <<>>)
    IN ToElements(c, list, props, state)

\* "store": where the component's `stores` entry of that id is called, which
\* then has a StoreSubscription; "inline": subscribe has no useCallback.
ToEffect(e, props, state) ==
    IF e.kind = "event" THEN UseEffectEvent
    ELSE IF e.kind = "store"
    THEN IF Has(e, "inline") THEN EveryRender(StoreSubscription(e.id))
         ELSE StoreSubscription(e.id)
    ELSE
    LET deps == IF Has(e, "deps") THEN Deps(e.deps, props, state) ELSE <<>>
        fx == IF e.kind = "handle" THEN ImperativeHandle(e.id, ForwardedRef(props), deps)
              ELSE IF e.kind = "layout" THEN LayoutEffect(e.id, deps)
              ELSE IF e.kind = "insertion" THEN InsertionEffect(e.id, deps)
              ELSE PassiveEffect(e.id, deps)
    IN IF Has(e, "deps") THEN fx ELSE EveryRender(fx)

Suspends(c, props, state, w) ==
    LET d == Type(c)
    IN /\ Has(d, "suspends")
       /\ Value(props, state, d.suspends.when[1]) = d.suspends.when[2]
       /\ d.suspends.resource \notin w.ready

RerenderMatch(w, props, state) ==
    LET lhs == Value(props, state, w[2])
    IN CASE w[1] = "eq" -> lhs = w[3]
         [] w[1] = "neq" -> lhs # w[3]
         [] w[1] = "lt" -> lhs < w[3]
         [] w[1] = "neqField" -> lhs # Value(props, state, w[3])

RerenderUpdates(c, props, state, actions) ==
    [i \in 1..Len(actions) |->
        LET a == actions[i]
        IN CASE a[1] = "set" -> Set(Self, a[2], a[3])
             [] a[1] = "add" -> Update(Self, a[2], "add", a[3])
             [] a[1] = "snap" -> Set(Self, a[2], Value(props, state, a[3]))
             [] a[1] = "dispatch" -> Reduce(Self, a[2], Reducers(c)[a[2]][1], a[3])]

NoRefVals == [x \in {} |-> 0]

RECURSIVE RenderAct(_, _, _, _, _, _)
RenderAct(c, res, actions, props, state, refVals) ==
    IF actions = <<>> THEN [res |-> res, refVals |-> refVals]
    ELSE LET a == Head(actions)
             cur(name) == IF name \in DOMAIN refVals THEN refVals[name] ELSE state[name]
             putRef(name, v) == [res |-> [res EXCEPT !.updates =
                                             Append(@, SetRef(Self, name, v))],
                                 refVals |-> (name :> v) @@ refVals]
             done ==
                CASE a[1] = "setref" -> putRef(a[2], a[3])
                  [] a[1] = "addref" -> putRef(a[2], cur(a[2]) + a[3])
                  [] a[1] = "keep" -> putRef(a[2], Value(props, state, a[3]))
                  [] a[1] = "store" ->
                       [res |-> [res EXCEPT !.world.stores[a[2]] = a[3]],
                        refVals |-> refVals]
                  [] a[1] = "addstore" ->
                       [res |-> [res EXCEPT !.world.stores[a[2]] = @ + a[3]],
                        refVals |-> refVals]
                  [] a[1] = "refguard" ->
                       LET v == Value(props, state, a[3])
                       IN IF cur(a[2]) = v THEN [res |-> res, refVals |-> refVals]
                          ELSE LET s1 == putRef(a[2], v)
                               IN RenderAct(c, s1.res, a[4], props, state, s1.refVals)
                  [] a[1] = "timer" ->
                       [res |-> [res EXCEPT !.tasks = Append(@, Timer(a[2], 0, a[3]))],
                        refVals |-> refVals]
                  [] a[1] = "cleartimer" ->
                       [res |-> CancelNamed(res, {a[2]}), refVals |-> refVals]
                  [] a[1] = "task" ->
                       [res |-> [res EXCEPT !.tasks = Append(@, Task(a[2], 0))],
                        refVals |-> refVals]
                  [] a[1] = "micro" ->
                       [res |-> [res EXCEPT !.tasks = Append(@, Microtask(a[2], 0))],
                        refVals |-> refVals]
         IN RenderAct(c, done.res, Tail(actions), props, state, done.refVals)

ScnRender(c, props, state, w) ==
    IF /\ Has(Type(c), "throws")
       /\ Value(props, state, Type(c).throws[1]) = Type(c).throws[2]
    THEN Throw
    ELSE IF Suspends(c, props, state, w) THEN Suspend
    ELSE LET d == Type(c)
             base == IF /\ Has(d, "rerender")
                        /\ RerenderMatch(d.rerender.when, props, state)
                     THEN Rerender(RerenderUpdates(c, props, state, d.rerender.actions))
                     ELSE LET fx == Opt(d, "effects", <<>>)
                              events == Opt(d, "events", <<>>)
                              \* reads: <<field, store>>, read from the world while rendering.
                              reads == Opt(d, "reads", <<>>)
                              seen == [f \in {reads[i][1] : i \in DOMAIN reads} |->
                                          w.stores[reads[CHOOSE i \in DOMAIN reads : reads[i][1] = f][2]]]
                          IN Output(Children(c, props, IF reads = <<>> THEN state ELSE state @@ seen),
                                    [i \in 1..Len(fx) |-> ToEffect(fx[i], props, state)],
                                    {events[i][1] : i \in 1..Len(events)})
         IN IF Has(d, "onRender")
            THEN WithSideEffect(base, RenderAct(c, Nothing(w), d.onRender, props, state, NoRefVals).res)
            ELSE base

Named(pairs, name) ==
    IF \E i \in 1..Len(pairs) : pairs[i][1] = name
    THEN pairs[CHOOSE i \in 1..Len(pairs) : pairs[i][1] = name][2]
    ELSE <<>>

RECURSIVE Act(_, _, _, _, _)
Act(c, result, actions, ctx, trans) ==
    IF actions = <<>> THEN result
    ELSE LET a == Head(actions)
             add(u) == [result EXCEPT !.updates =
                            Append(@, IF trans THEN Transition(u) ELSE u)]
             next ==
                CASE a[1] = "set" -> add(Set(ctx.self, a[2], a[3]))
                  [] a[1] = "add" -> add(Update(ctx.self, a[2], "add", a[3]))
                  [] a[1] = "mul" -> add(Update(ctx.self, a[2], "mul", a[3]))
                  \* setN(n + d) with the n of the render that made the closure
                  [] a[1] = "from" -> add(Set(ctx.self, a[2],
                                              Value(ctx.props, ctx.state, a[2]) + a[3]))
                  [] a[1] = "dispatch" -> add(Reduce(ctx.self, a[2], Reducers(c)[a[2]][1], a[3]))
                  [] a[1] = "setref" -> [result EXCEPT !.updates =
                                             Append(@, SetRef(ctx.self, a[2], a[3]))]
                  [] a[1] = "addref" -> [result EXCEPT !.updates =
                                             Append(@, SetRef(ctx.self, a[2],
                                                              ReadRef(ctx, a[2], 0) + a[3]))]
                  [] a[1] = "addstore" -> [result EXCEPT !.world.stores[a[2]] = @ + a[3]]
                  \* ref.current = n, with the n of the render
                  [] a[1] = "keep" -> [result EXCEPT !.updates =
                                           Append(@, SetRef(ctx.self, a[2],
                                                            Value(ctx.props, ctx.state, a[3])))]
                  \* <<"snap", hook, name>>: setHook(name), with the name of
                  \* the render that made the closure
                  [] a[1] = "snap" -> add(Set(ctx.self, a[2], Value(ctx.props, ctx.state, a[3])))
                  \* <<"save", store, ref>>: the store becomes ref.current
                  [] a[1] = "save" -> [result EXCEPT !.world.stores[a[2]] = ReadRef(ctx, a[3], 0)]
                  \* <<"see", store, name>>: the store becomes what an effect
                  \* event reads as name
                  [] a[1] = "see" ->
                       LET now == EffectEventCtx(ctx)
                       IN [result EXCEPT !.world.stores[a[2]] = Value(now.props, now.state, a[3])]
                  \* setHook(ref.current)
                  [] a[1] = "fromref" -> add(Set(ctx.self, a[2], ReadRef(ctx, a[3], 0)))
                  [] a[1] = "store" -> [result EXCEPT !.world.stores[a[2]] = a[3]]
                  [] a[1] = "storefrom" ->
                       [result EXCEPT !.world.stores[a[2]] = Value(ctx.props, ctx.state, a[3])]
                  \* <<"start", isPending, actions>>: startTransition of useTransition.
                  [] a[1] = "start" ->
                       LET inner == Act(c, [result EXCEPT !.updates = <<>>], a[3], ctx, FALSE)
                       IN [inner EXCEPT !.updates = result.updates
                              \o StartTransition(ctx.self, a[2], inner.updates)]
                  \* <<"async", isPending, actions, task>>: an async startTransition
                  \* callback that does the actions, awaits, and does the task's.
                  [] a[1] = "async" ->
                       LET inner == Act(c, [result EXCEPT !.updates = <<>>], a[3], ctx, FALSE)
                       IN [inner EXCEPT
                              !.updates = result.updates
                                  \o StartTransition(ctx.self, a[2], inner.updates),
                              !.tasks = Append(@, Action(a[4], 0))]
                  [] a[1] = "optimistic" ->
                       add(AddOptimistic(ctx.self, a[2], "add", a[3]))
                  \* <<"act", field, isPending, arg>>: dispatch in a transition.
                  [] a[1] = "act" -> add(DispatchAction(ctx.self, a[2], a[3], a[4]))
                  \* <<"call", ref, method>>: ref.current?.method()
                  [] a[1] = "call" ->
                       [result EXCEPT !.updates =
                            Append(@, Invoke(ReadRef(ctx, a[2], NoHandle), a[3], 0))]
                  \* <<"peek", field, ref, theirs>>: set field to what the handle
                  \* returns for the child's `theirs`.
                  [] a[1] = "peek" ->
                       LET h == ReadRef(ctx, a[3], NoHandle)
                       IN IF h = NoHandle THEN result
                          ELSE add(Set(ctx.self, a[2], h.ctx.state[a[4]]))
                  \* <<"flush", actions, then>>: flushSync and what follows it,
                  \* the last action of its list.
                  [] a[1] = "flush" -> FlushSync(Act(c, result, a[2], ctx, FALSE), a[3])
                  [] a[1] \in {"listen", "unlisten", "emit"} ->
                       [result EXCEPT !.updates = Append(@,
                            CASE a[1] = "listen" -> Listen(ctx.self, a[2])
                              [] a[1] = "unlisten" -> Unlisten(ctx.self, a[2])
                              [] a[1] = "emit" -> DispatchEvent(a[2]))]
                  [] a[1] = "task" -> [result EXCEPT !.tasks = Append(@, Task(a[2], 0))]
                  \* <<"timer", task, delay>>: setTimeout; <<"cleartimer", task>>:
                  \* clearTimeout of every one of that task that this instance has.
                  [] a[1] = "timer" -> [result EXCEPT !.tasks = Append(@, Timer(a[2], 0, a[3]))]
                  [] a[1] = "cleartimer" -> CancelNamed(result, {a[2]})
                  [] a[1] = "micro" -> [result EXCEPT !.tasks = Append(@, Microtask(a[2], 0))]
                  [] a[1] = "transition" -> Act(c, result, a[2], ctx, TRUE)
         IN Act(c, next, Tail(actions), ctx, trans)

ScnDo(c, action, ctx, w) ==
    LET d == Type(c)
        \* A ref callback's setup is its attach, its cleanup its detach.
        effect(id) == IF Has(d, "callbacks") /\ id \in DOMAIN d.callbacks
                      THEN d.callbacks[id]
                      ELSE d.effects[CHOOSE i \in 1..Len(d.effects) : d.effects[i].id = id]
        part == IF Has(d, "callbacks") /\ action[2] \in DOMAIN d.callbacks
                THEN IF action[1] = "setup" THEN "attach" ELSE "detach"
                ELSE action[1]
        method(m) == CASE m = "componentDidMount" -> d.class.didMount
                       [] m = "componentWillUnmount" -> d.class.willUnmount
                       [] m = "componentDidCatch" -> d.class.didCatch
        actions ==
            IF action[1] = "method" THEN d.methods[action[3]] ELSE
            IF action[1] = "flushed" THEN action[2] ELSE
            IF action[1] = "recoverableError" THEN Opt(S, "recovered", <<>>) ELSE
            IF action[1] \in {"action", "submit"} THEN <<>> ELSE
            IF action[1] \in {"componentDidMount", "componentWillUnmount",
                              "componentDidCatch"}
            THEN method(action[1]) ELSE
            \* "didUpdate": [field, actions] runs them when the field changed.
            IF action[1] = "componentDidUpdate"
            THEN LET u == d.class.didUpdate
                 IN IF Value(action[2], action[3], u[1]) # Value(ctx.props, ctx.state, u[1])
                    THEN u[2] ELSE <<>>
            ELSE CASE action[1] \in {"setup", "cleanup"} -> Opt(effect(action[2]), part, <<>>)
              \* listens: what an event of the world, or an DispatchEvent, makes it do.
              [] action[1] = "event" ->
                   Named(Opt(d, "listens", <<>>) \o Opt(d, "events", <<>>), action[2])
              [] action[1] = "task" -> Named(Opt(d, "tasks", <<>>), action[2])
        seen == IF action[1] = "task" THEN [w EXCEPT !.ready = @ \cup {action[2]}] ELSE w
    \* The action of useActionState adds its argument to the state.
    \* submits: <<form, actions>>, or <<form, actions, task>> for an action
    \* that then awaits and does the task's.
    IN IF action[1] = "submit"
       THEN LET all == d.submits
                it == all[CHOOSE i \in DOMAIN all : all[i][1] = action[2]]
                done == Act(c, Nothing(seen), it[2], ctx, FALSE)
            IN IF Len(it) = 2 THEN done
               ELSE [done EXCEPT !.tasks = Append(@, Action(it[3], 0))]
       ELSE IF action[1] = "action"
       THEN Result(w, <<Set(ctx.self, action[2], action[3] + action[4])>>, <<>>)
       ELSE Act(c, Nothing(seen), actions, ctx, FALSE)

AllStores == UNION {{Opt(Type(c), "stores", <<>>)[i] :
                        i \in DOMAIN Opt(Type(c), "stores", <<>>)} : c \in DOMAIN S.components}

ScnApply(fn, value, arg) ==
    CASE fn = "getDerivedStateFromProps" ->
           LET f == Type(arg.type).class.derive
           IN [value EXCEPT ![f[1]] = arg.props[f[2]] + 100]
      [] fn = "getDerivedStateFromError" ->
           LET f == Type(arg.type).class.catch
           IN [value EXCEPT ![f[1]] = f[2]]
      [] fn = "shouldComponentUpdate" ->
           LET f == Type(value.type).class.skip
           IN arg.state[f[1]] # f[2]
      [] \E s \in AllStores : s[1] = fn ->
           value.stores[(CHOOSE s \in AllStores : s[1] = fn)[2]]
      [] \E m \in AllMemos : m[1] = fn ->
           Sum((CHOOSE m \in AllMemos : m[1] = fn)[3], value, arg)
      [] fn = "add" -> value + arg
      [] fn = "mul" -> value * arg
      [] fn = "max" -> IF arg > value THEN arg ELSE value

----------------------------------------------------------------------------
(* The script: each step happens when React is quiescent. *)

RECURSIVE Concat(_)
Concat(ss) == IF ss = <<>> THEN <<>> ELSE Head(ss) \o Concat(Tail(ss))

(* The screen is read in document order: the root's container, then the    *)
(* container of each portal in S.portals. `in` is the one p is in.         *)
RECURSIVE VisibleIn(_, _, _, _)
VisibleIn(nodes, p, in, want) ==
    IF nodes[p].hidden THEN <<>>
    ELSE IF nodes[p].type = "$suspense" /\ nodes[p].showing = "dehydrated"
            /\ nodes[p].ssr \in {"ready", "streaming"}
    THEN VisibleIn(nodes[p].ssrTree, p, in, want)
    ELSE LET inside == IF nodes[p].type = "$portal" THEN nodes[p].key ELSE in
         IN (IF nodes[p].type \in {"$suspense", "$host", "$provider", "$text", "$portal", "$form",
                                   "$activity"}
                \/ inside # want
             THEN <<>>
             ELSE <<[c |-> nodes[p].type, k |-> nodes[p].key, s |-> nodes[p].state]>>)
            \o Concat([i \in 1..Len(nodes[p].kids) |-> VisibleIn(nodes, nodes[p].kids[i], inside, want)])

Visible(p, in, want) == VisibleIn(tree, p, in, want)

Containers == <<"">> \o Opt(S, "portals", <<>>)

\* What is on the screen.
Shown == IF status = "unmounted" THEN <<>>
         ELSE Concat([i \in 1..Len(Containers) |-> Visible(RootPath, "", Containers[i])])

(* A step is one action, or `now`: several in one macrotask, with no chance  *)
(* for React to render in between.                                           *)
Actions(s) == IF Has(s, "now") THEN s.now ELSE <<s>>

Perform(a) ==
    \/ /\ Has(a, "stream")
       /\ LET prev == {S.steps[j].stream : j \in {k \in 1..step[1] : Has(S.steps[k], "stream")}}
              sw == [ScnServerWorld EXCEPT !.ready = @ \cup prev \cup {a.stream}]
          IN \E p \in DOMAIN tree : StreamBoundary(p, sw)
    \/ /\ Has(a, "event")
       /\ \E p \in Instances(a.event[1]) :
              /\ tree[p].key = a.event[2]
              /\ Dispatch(p, a.event[3])
    \/ /\ Has(a, "submit")
       /\ \E p \in DOMAIN tree :
              /\ tree[p].type = "$form"
              /\ tree[p].el.props.owner = a.submit[1]
              /\ tree[p].el.props.key = a.submit[2]
              /\ tree[p].el.props.form = a.submit[3]
              /\ SubmitForm(p)
    \/ /\ Has(a, "task")
       /\ \E n \in DOMAIN tasks : FinishTask(n)
    \/ /\ Has(a, "unmount")
       /\ Unmount
    \* events: <<component, key, event>> handlers, dispatched in this order.
    \/ /\ Has(a, "events")
       /\ \A i \in DOMAIN a.events : \E p \in Instances(a.events[i][1]) : tree[p].key = a.events[i][2]
       /\ LET target(e) == CHOOSE p \in Instances(e[1]) : tree[p].key = e[2]
              steps == [i \in DOMAIN a.events |->
                           DomEvent([path |-> target(a.events[i]), gen |-> tree[target(a.events[i])].gen],
                                    a.events[i][3])]
          IN Happen(Result(world, <<>>, <<DomEvents(steps)>>))
    \* world: an Env result that does these actions.
    \/ /\ Has(a, "world")
       /\ LET done == Act("$world", Nothing(world), a.world,
                          [self |-> [path |-> <<>>, gen |-> 0], props |-> NoState,
                           state |-> NoState], FALSE)
          \* discrete: the event of the world is a discrete one in React.
          IN Happen(IF Has(a, "discrete") THEN Discrete(done) ELSE done)

\* tear: the store changes while React renders, after the component it names.
Torn(a) ==
    LET t == a.tear
        started == IF Has(t, "task") THEN <<Task(t.task, 0)>> ELSE <<>>
        emitted == IF Has(t, "emit") THEN <<DispatchEvent(t.emit)>> ELSE <<>>
    IN Tear(Result([world EXCEPT !.stores[t.store[1]] = t.store[2]], emitted, started),
            LAMBDA node : node.type = t.after[1] /\ node.key = t.after[2])

(* step = <<the step being taken, its actions taken so far>>. screens has    *)
(* what was shown as each step started.                                      *)
NoTimers == \A n \in DOMAIN tasks : ~IsTimer(tasks[n])
NoSequence == \A n \in DOMAIN tasks : ~IsDomEvents(tasks[n])

(* Every timer runs out before the next step, as the harness waits for them. *)
Timing ==
    /\ step[2] = 0
    /\ Elapse \/ \E n \in DOMAIN tasks : IsTimer(tasks[n]) /\ FinishTask(n)
    /\ UNCHANGED <<step, screens>>

\* An early first step comes right after the first commit, before anything else.
Early == /\ step = <<0, 0>> /\ Len(S.steps) > 0 /\ Has(S.steps[1], "early")
         /\ status = "mounted" /\ EventReady

Script ==
    /\ step[2] = 0 => (Quiescent \/ Early) /\ NoTimers /\ NoSequence /\ step[1] < Len(S.steps)
    /\ LET i == IF step[2] = 0 THEN step[1] + 1 ELSE step[1]
           n == step[2] + 1
       IN /\ Perform(Actions(S.steps[i])[n])
          /\ step' = <<i, IF n = Len(Actions(S.steps[i])) THEN 0 ELSE n>>
    /\ screens' = IF step[2] = 0 THEN Append(screens, Shown) ELSE screens

ScnInit == Init /\ step = <<0, 0>> /\ screens = <<>>
\* A step with `tear` is its event, then the render the store changes under.
Tearing == step[1] > 0 /\ step[2] = 0 /\ Has(S.steps[step[1]], "tear")

(* The startup tasks finish before the first render, or once React has     *)
(* nothing left to do after it, and all before the script starts.          *)
Starting == Has(S, "startup") /\ step = <<0, 0>>
            /\ \E n \in DOMAIN tasks : tasks[n].type = "$world"
Startup ==
    /\ Starting
    /\ status = "new" \/ Quiescent
    /\ \E n \in DOMAIN tasks : tasks[n].type = "$world" /\ FinishTask(n)
    /\ UNCHANGED <<step, screens>>

\* The events of a step come one after the other before the next step.
Sequence ==
    /\ \E n \in DOMAIN tasks : IsDomEvents(tasks[n]) /\ FinishTask(n)
    /\ UNCHANGED <<step, screens>>

ScnNext == IF Early THEN Script ELSE
           \/ Startup
           \/ Sequence
           \/ /\ step[2] = 0 /\ Internal /\ UNCHANGED <<step, screens>>
              \* The transition renders only as the script says.
              /\ ~(Tearing /\ world.stores[S.steps[step[1]].tear.store[1]]
                              # S.steps[step[1]].tear.store[2]
                  /\ passive = <<>>)
           \/ /\ Tearing /\ Torn(S.steps[step[1]]) /\ UNCHANGED <<step, screens>>
           \/ Timing
           \/ ~Starting /\ Script

Report ==
    Quiescent /\ NoTimers /\ NoSequence /\ step = <<Len(S.steps), 0>> => PrintT(<<"LOG",
        ToJson(Append(log, [e |-> "ui", screens |-> Append(screens, Shown)]))>>)
=============================================================================

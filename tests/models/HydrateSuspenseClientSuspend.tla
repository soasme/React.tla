-------------------- MODULE HydrateSuspenseClientSuspend --------------------
(***************************************************************************)
(* Selective hydration keeps server HTML when a ready boundary suspends on *)
(* the client with SuspendOn, while a ready sibling hydrates and handles   *)
(* events independently. Once Resolve settles the promise, it hydrates.    *)
(***************************************************************************)
EXTENDS React

App == Hydrate([ready |-> TRUE], Element("App", NoProps))
World == [ready |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("a", <<Element("FBA", NoProps)>>, <<Element("A", NoProps)>>),
                    Suspense("b", <<Element("FBB", NoProps)>>, <<Element("B", NoProps)>>)>>,
                  <<>>, {})
      [] type = "A" ->
           IF w.ready THEN Output(<<Text("A")>>, <<>>, {}) ELSE SuspendOn("p", 1)
      [] type = "B" ->
           Output(<<Text("B")>>, <<>>, IF state.n = 0 THEN {"inc"} ELSE {})
      [] OTHER -> Output(<<Text("fb")>>, <<>>, {})

Hooks(type, props) ==
    IF type = "B" THEN [n |-> 0] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF action = <<"event", "inc">>
    THEN Result(w, <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<>>)
    ELSE Nothing(w)

Changes(w) ==
    IF ~w.ready
    THEN {Result([w EXCEPT !.ready = TRUE], <<Resolve("p", 1)>>, <<>>)}
    ELSE {}

NoClientFallback ==
    Instances("FBA") = {} /\ Instances("FBB") = {}

BWorksWhileASuspends ==
    Quiescent /\ ~world.ready =>
        Instances("A") = {} /\ Instances("B") # {}

AEventuallyHydrates ==
    Quiescent /\ world.ready =>
        Instances("A") # {} /\ Instances("B") # {}

ClickBounds ==
    \A p \in Instances("B") : StateOf(p).n <= 1
=============================================================================

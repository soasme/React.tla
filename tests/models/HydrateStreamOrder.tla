------------------------- MODULE HydrateStreamOrder -------------------------
(***************************************************************************)
(* StreamHydrate streams suspended Suspense boundaries in any order.       *)
(*                                                                         *)
(* Boundaries "a" and "b" both suspend in the server shell and stream once *)
(* ready. Each boundary hydrates and handles clicks as soon as its HTML    *)
(* arrives, even while its sibling is still streaming.                     *)
(***************************************************************************)
EXTENDS React

ServerWorld == [ready |-> {}]
StreamedWorld == [ready |-> {"a", "b"}]
App == StreamHydrate(ServerWorld, StreamedWorld, Element("App", NoProps))
World == [ready |-> {"a", "b"}]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("a", <<Element("FBA", NoProps)>>, <<Element("A", NoProps)>>),
                    Suspense("b", <<Element("FBB", NoProps)>>, <<Element("B", NoProps)>>)>>,
                  <<>>, {})
      [] type = "A" ->
           IF "a" \in w.ready
           THEN Output(<<Text("A")>>, <<>>, IF state.n = 0 THEN {"inc"} ELSE {})
           ELSE Suspend
      [] type = "B" ->
           IF "b" \in w.ready
           THEN Output(<<Text("B")>>, <<>>, IF state.n = 0 THEN {"inc"} ELSE {})
           ELSE Suspend
      [] OTHER -> Output(<<Text("fb")>>, <<>>, {})

Hooks(type, props) ==
    IF type \in {"A", "B"} THEN [n |-> 0] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF action = <<"event", "inc">>
    THEN Result(w, <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<>>)
    ELSE Nothing(w)

NoClientFallback ==
    Instances("FBA") = {} /\ Instances("FBB") = {}

Bounds ==
    /\ \A p \in Instances("A") : StateOf(p).n <= 1
    /\ \A p \in Instances("B") : StateOf(p).n <= 1

QuiescentEndsReady ==
    (Quiescent /\ \A p \in DOMAIN tree : tree[p].ssr # "streaming") =>
        Instances("A") # {} /\ Instances("B") # {}
=============================================================================

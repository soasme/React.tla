------------------------- MODULE SetStateCallbackLanes -------------------------
(***************************************************************************)
(* Transition setState callback queued before a sync setState callback:    *)
(* the sync commit runs only the sync callback, and when the transition    *)
(* commit replays the "done" sync update, the sync callback must NOT run a *)
(* second time (#66).                                                      *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [trace |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF ~state.clicked THEN {"go"} ELSE {})

Hooks(type, props) ==
    ClassState([a |-> 0, b |-> 0, clicked |-> FALSE], {"componentDidUpdate"})

Act(type, action, ctx, w) ==
    CASE action = <<"event", "go">> ->
           Result(w, <<Set(ctx.self, "clicked", TRUE),
                       Transition(WithCallback(Set(ctx.self, "a", 1), "trans")),
                       WithCallback(Set(ctx.self, "b", 1), "sync")>>, <<>>)
      [] action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.trace = Append(@, <<"cdu", ctx.state.a, ctx.state.b>>)])
      [] action[1] = "setStateCallback" ->
           Nothing([w EXCEPT !.trace = Append(@, <<action[2], ctx.state.a, ctx.state.b>>)])
      [] OTHER -> Nothing(w)

Expected ==
    << <<"cdu", 0, 1>>, <<"sync", 0, 1>>,
       <<"cdu", 1, 1>>, <<"trans", 1, 1>> >>

SyncRunsOnceBeforeTrans ==
    (Quiescent /\ \E p \in Instances("App") : StateOf(p).clicked) =>
        world.trace = Expected
=============================================================================

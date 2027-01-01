--------------------------- MODULE SuspendTransition ---------------------------
(***************************************************************************)
(* A transition that suspends on SuspendOn("page", 2) keeps showing page 1 *)
(* and stays blocked across unrelated Env changes (ready2 becoming TRUE)   *)
(* until Resolve("page", 2) settles its waited promise.                    *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [ready2 |-> FALSE, settled2 |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("s", <<Element("Fallback", NoProps)>>,
                             <<Element("Page", [id |-> state.page])>>)>>,
                  <<>>,
                  IF ~state.started THEN {"next"} ELSE {})
      [] type = "Page" ->
           IF props.id = 2 /\ ~w.ready2 THEN SuspendOn("page", 2)
           ELSE Output(<<>>, <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [page |-> 1, started |-> FALSE]
    ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "App" /\ action = <<"event", "next">>
    THEN Result(w, <<Set(ctx.self, "started", TRUE),
                     Transition(Set(ctx.self, "page", 2))>>, <<>>)
    ELSE Nothing(w)

\* Flip ready2 only after the transition has actually suspended, so we test
\* that ready data without Resolve does not unblock it.
ReadyWithoutResolve ==
    /\ ~world.ready2
    /\ blocked.on
    /\ Happen(Result([world EXCEPT !.ready2 = TRUE], <<>>, <<>>))

ResolvePage2 ==
    /\ world.ready2
    /\ ~world.settled2
    /\ Happen(Result([world EXCEPT !.settled2 = TRUE], <<Resolve("page", 2)>>, <<>>))

Run == Init /\ [][Next \/ ReadyWithoutResolve \/ ResolvePage2]_vars

TransitionWaitsForPromise ==
    Quiescent /\ ~world.settled2 =>
        \A p \in Instances("Page") : PropsOf(p).id = 1

CommitsWhenSettled ==
    (Quiescent /\ world.settled2 /\ world.ready2
     /\ \E a \in Instances("App") : StateOf(a).started) =>
        \A p \in Instances("Page") : PropsOf(p).id = 2
=============================================================================

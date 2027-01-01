--------------------- MODULE SharedTimerRestartCancel ----------------------
(***************************************************************************)
(* Starting a new Shared(Timer) with the same (name, arg) clears any       *)
(* earlier settled entry so clearing round 2's timer leaves Waiter pending *)
(* instead of waking it with round 1's outcome (#168).                     *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [round |-> 1, round1Done |-> FALSE, round2Fired |-> FALSE,
          cleared |-> FALSE, afterFired |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.phase \in {"waiting", "cleared"} THEN <<Element("Waiter", NoProps)>> ELSE <<>>,
                  <<PassiveEffect("start", <<>>)>>,
                  IF state.phase = "ready" THEN {"restart"}
                  ELSE IF state.phase = "waiting" THEN {"clear"}
                  ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("join", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [phase |-> "init"]
      [] OTHER -> [got |-> FALSE]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"setup", "start">> ->
           Result(w, <<>>, <<Shared(Timer("t", 1, 1))>>)
      [] type = "App" /\ action = <<"event", "restart">> ->
           Result([w EXCEPT !.round = 2],
                  <<Set(ctx.self, "phase", "waiting")>>,
                  <<Shared(Timer("t", 1, 1))>>)
      [] type = "App" /\ action = <<"event", "clear">> ->
           Cancel(Result([w EXCEPT !.cleared = ~w.round2Fired],
                         <<Set(ctx.self, "phase", "cleared")>>,
                         <<Timer("after", 0, 2)>>),
                  {Timer("t", 1, 1)})
      [] type = "Waiter" /\ action = <<"setup", "join">> ->
           Result(w, <<>>, <<Await("t", 1)>>)
      [] type = "App" /\ action = <<"task", "t", 1>> ->
           IF w.round = 1 THEN Result([w EXCEPT !.round1Done = TRUE],
                                      <<Set(ctx.self, "phase", "ready")>>, <<>>)
           ELSE Nothing([w EXCEPT !.round2Fired = TRUE])
      [] type = "App" /\ action = <<"task", "after", 0>> ->
           Nothing([w EXCEPT !.afterFired = TRUE])
      [] type = "Waiter" /\ action = <<"task", "t", 1>> ->
           Result(w, <<Set(ctx.self, "got", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.afterFired
    /\ \A p \in Instances("App") : StateOf(p).phase = "cleared"
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ClearedRound2StaysPending ==
    world.cleared =>
        ~world.round2Fired /\ \A p \in Instances("Waiter") : ~StateOf(p).got
=============================================================================

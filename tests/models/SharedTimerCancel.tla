------------------------- MODULE SharedTimerCancel -------------------------
(***************************************************************************)
(* Cancelling a Shared(Timer) via Cancel or CancelNamed is clearTimeout:   *)
(* the timer is dropped so it never fires and other Awaiters stay pending  *)
(* (#168). Starter starts two Shared(Timer)s of delay 1; Waiter awaits     *)
(* both and runs a delay-2 witness timer so time advances past delay 1.    *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [clearedT1 |-> FALSE, clearedT2 |-> FALSE,
          t1Fired |-> FALSE, t2Fired |-> FALSE, afterFired |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output((IF state.showA THEN <<Element("Starter", NoProps)>> ELSE <<>>)
                  \o <<Element("Waiter", NoProps)>>,
                  <<>>,
                  IF state.showA THEN {"clear"} ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [showA |-> TRUE]
      [] type = "Starter" -> [none |-> FALSE]
      [] OTHER -> [gotT1 |-> FALSE, gotT2 |-> FALSE]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "clear">> ->
           Result(w, <<Set(ctx.self, "showA", FALSE)>>, <<>>)
      [] type = "Starter" /\ action = <<"setup", "load">> ->
           Result(w, <<>>, <<Shared(Timer("t1", 1, 1)), Shared(Timer("t2", 1, 1))>>)
      [] type = "Starter" /\ action = <<"cleanup", "load">> ->
           CancelNamed(
               Cancel(Nothing([w EXCEPT !.clearedT1 = ~w.t1Fired,
                                        !.clearedT2 = ~w.t2Fired]),
                      {Timer("t1", 1, 1)}),
               {"t2"})
      [] type = "Waiter" /\ action = <<"setup", "load">> ->
           Result(w, <<>>, <<Await("t1", 1), Await("t2", 1), Timer("after", 0, 2)>>)
      [] action = <<"task", "t1", 1>> ->
           IF type = "Starter" THEN Nothing([w EXCEPT !.t1Fired = TRUE])
           ELSE Result(w, <<Set(ctx.self, "gotT1", TRUE)>>, <<>>)
      [] action = <<"task", "t2", 1>> ->
           IF type = "Starter" THEN Nothing([w EXCEPT !.t2Fired = TRUE])
           ELSE Result(w, <<Set(ctx.self, "gotT2", TRUE)>>, <<>>)
      [] action = <<"task", "after", 0>> ->
           Nothing([w EXCEPT !.afterFired = TRUE])
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.afterFired
    /\ \A p \in Instances("App") : ~StateOf(p).showA
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ClearedStaysPending ==
    /\ world.clearedT1 =>
          ~world.t1Fired /\ \A p \in Instances("Waiter") : ~StateOf(p).gotT1
    /\ world.clearedT2 =>
          ~world.t2Fired /\ \A p \in Instances("Waiter") : ~StateOf(p).gotT2

UnclearSettles ==
    (Quiescent /\ world.afterFired) =>
        \A p \in Instances("Waiter") :
            /\ (~world.clearedT1 => StateOf(p).gotT1)
            /\ (~world.clearedT2 => StateOf(p).gotT2)

NeverClearedAfter == ~(world.clearedT1 /\ world.clearedT2 /\ world.afterFired)
NeverWaiterGot == \A p \in Instances("Waiter") : ~(StateOf(p).gotT1 /\ StateOf(p).gotT2)
=============================================================================

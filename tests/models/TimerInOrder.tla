---------------------------- MODULE TimerInOrder ----------------------------
(***************************************************************************)
(* Same-name Timers under InOrder fire in due order, then set order, so an *)
(* earlier timer with a longer delay does not block a later one (#160).    *)
(* Mixed same-name Timer and Task still keep set order.                    *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(4, App)
World == [fired |-> <<>>, mixed |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Timer("t", 1, 2)),
           InOrder(Timer("t", 2, 1)),
           InOrder(Timer("t", 3, 1)),
           InOrder(Timer("t", 4, 0)),
           InOrder(Timer("m", 1, 2)),
           InOrder(Task("m", 2))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action[1] = "task" /\ action[2] = "t" ->
           Nothing([w EXCEPT !.fired = Append(@, <<action[3], clock>>)])
      [] action[1] = "task" /\ action[2] = "m" ->
           Nothing([w EXCEPT !.mixed = Append(@, action[3])])

Expected == <<<<4, 0>>, <<2, 1>>, <<3, 1>>, <<1, 2>>>>
ExpectedMixed == <<1, 2>>

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

DueThenSetOrder ==
    /\ Len(world.fired) <= Len(Expected)
    /\ \A i \in DOMAIN world.fired : world.fired[i] = Expected[i]

MixedOrder ==
    /\ Len(world.mixed) <= Len(ExpectedMixed)
    /\ \A i \in DOMAIN world.mixed : world.mixed[i] = ExpectedMixed[i]

AllFiredAtRest ==
    (Quiescent /\ tasks = <<>>) =>
        /\ world.fired = Expected
        /\ world.mixed = ExpectedMixed
=============================================================================

---------------------------- MODULE TimerInOrder ----------------------------
(***************************************************************************)
(* Same-name Timers under InOrder fire in due order, then set order (#160),*)
(* and same-name non-timer Tasks under InOrder keep set order, independent *)
(* of Timers (#164): neither blocks the other.                             *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(4, App)
World == [fired |-> <<>>, mtimer |-> <<>>, mtasks |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Timer("t", 1, 2)),
           InOrder(Timer("t", 2, 1)),
           InOrder(Timer("t", 3, 1)),
           InOrder(Timer("t", 4, 0)),
           InOrder(Timer("m", 1, 2)),
           InOrder(Task("m", 2)),
           InOrder(Task("m", 3))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action[1] = "task" /\ action[2] = "t" ->
           Nothing([w EXCEPT !.fired = Append(@, <<action[3], clock>>)])
      [] action = <<"task", "m", 1>> ->
           Nothing([w EXCEPT !.mtimer = Append(@, <<action[3], clock>>)])
      [] action[1] = "task" /\ action[2] = "m" ->
           Nothing([w EXCEPT !.mtasks = Append(@, action[3])])

Expected == <<<<4, 0>>, <<2, 1>>, <<3, 1>>, <<1, 2>>>>
ExpectedTimer == <<<<1, 2>>>>
ExpectedTasks == <<2, 3>>

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

DueThenSetOrder ==
    /\ Len(world.fired) <= Len(Expected)
    /\ \A i \in DOMAIN world.fired : world.fired[i] = Expected[i]

MixedOrder ==
    /\ Len(world.mtimer) <= Len(ExpectedTimer)
    /\ \A i \in DOMAIN world.mtimer : world.mtimer[i] = ExpectedTimer[i]
    /\ Len(world.mtasks) <= Len(ExpectedTasks)
    /\ \A i \in DOMAIN world.mtasks : world.mtasks[i] = ExpectedTasks[i]

AllFiredAtRest ==
    (Quiescent /\ tasks = <<>>) =>
        /\ world.fired = Expected
        /\ world.mtimer = ExpectedTimer
        /\ world.mtasks = ExpectedTasks
=============================================================================

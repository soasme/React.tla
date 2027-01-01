-------------------------- MODULE TimerTaskInOrder --------------------------
(***************************************************************************)
(* Under InOrder with one name, Timer(2), Task, Timer(0), Task must not    *)
(* deadlock: Timers fire by due time then set order (Timer(0), Timer(2)),  *)
(* and non-timer Tasks keep set order (2, 4), independent of Timers        *)
(* (#162, #164).                                                           *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(4, App)
World == [timers |-> <<>>, plain |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Timer("x", 1, 2)),
           InOrder(Task("x", 2)),
           InOrder(Timer("x", 3, 0)),
           InOrder(Task("x", 4))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action[1] = "task" /\ action[3] \in {1, 3} ->
           Nothing([w EXCEPT !.timers = Append(@, <<action[3], clock>>)])
      [] action[1] = "task" ->
           Nothing([w EXCEPT !.plain = Append(@, action[3])])

ExpectedTimers == <<<<3, 0>>, <<1, 2>>>>
ExpectedPlain == <<2, 4>>

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

TimersAndTasksOrdered ==
    /\ Len(world.timers) <= Len(ExpectedTimers)
    /\ \A i \in DOMAIN world.timers : world.timers[i] = ExpectedTimers[i]
    /\ Len(world.plain) <= Len(ExpectedPlain)
    /\ \A i \in DOMAIN world.plain : world.plain[i] = ExpectedPlain[i]

AllFiredAtRest ==
    (Quiescent /\ tasks = <<>>) =>
        /\ world.timers = ExpectedTimers
        /\ world.plain = ExpectedPlain
=============================================================================

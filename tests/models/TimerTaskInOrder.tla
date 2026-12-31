-------------------------- MODULE TimerTaskInOrder --------------------------
(***************************************************************************)
(* Under InOrder with one name, Timer(2), Task, Timer(0), Task must not    *)
(* deadlock: Timer(0) fires when due even across the intervening Task, and *)
(* the non-timer Tasks wait for earlier same-name timers and tasks (#162). *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(4, App)
World == [fired |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Timer("x", 1, 2)),
           InOrder(Task("x", 2)),
           InOrder(Timer("x", 3, 0)),
           InOrder(Task("x", 4))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action[1] = "task" ->
           Nothing([w EXCEPT !.fired = Append(@, <<action[3], clock>>)])

Expected == <<<<3, 0>>, <<1, 2>>, <<2, 2>>, <<4, 2>>>>

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

TimersAndTasksOrdered ==
    /\ Len(world.fired) <= Len(Expected)
    /\ \A i \in DOMAIN world.fired : world.fired[i] = Expected[i]

AllFiredAtRest ==
    (Quiescent /\ tasks = <<>>) => world.fired = Expected
=============================================================================

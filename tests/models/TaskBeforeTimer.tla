-------------------------- MODULE TaskBeforeTimer ---------------------------
(***************************************************************************)
(* A Task set before a Timer under InOrder with the same name: as in a     *)
(* browser, timers and non-timer tasks are separate task sources, so       *)
(* neither blocks the other and either may finish first (#164).            *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(2, App)
World == [fired |-> <<>>]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Task("x", 1)), InOrder(Timer("x", 2, 1))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action[1] = "task" ->
           Nothing([w EXCEPT !.fired = Append(@, <<action[3], clock>>)])

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

TimerOnTime ==
    \A i \in DOMAIN world.fired :
        world.fired[i][1] = 2 => world.fired[i][2] = 1

AllFiredAtRest ==
    (Quiescent /\ tasks = <<>>) =>
        /\ Len(world.fired) = 2
        /\ {world.fired[i][1] : i \in DOMAIN world.fired} = {1, 2}

\* Both fail: neither blocks the other (TaskBeforeTimerFirst/Second.cfg).
TaskAlwaysFirst == world.fired # <<>> => world.fired[1][1] = 1
TimerAlwaysFirst == world.fired # <<>> => world.fired[1][1] = 2
=============================================================================

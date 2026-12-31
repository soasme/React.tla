------------------------------- MODULE Timers -------------------------------
(***************************************************************************)
(* Timers finish when they are due, the earliest first and then in the     *)
(* order they were started, after the passive effects unless due at once;  *)
(* a late one may slip; CancelNamed gives up by name; WhenQuiescent holds  *)
(* even a 0-delay timer until React is idle (issues #116, #75).            *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
Root == WithClock(6, App)
World == [fired |-> <<>>, passive |-> FALSE, soon |-> FALSE, idleEarly |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<LayoutEffect("start", <<>>), PassiveEffect("after", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<Timer("first", 0, 2), Timer("second", 0, 2), Timer("early", 0, 1),
           Late(Timer("late", 0, 1), 2), Timer("msg", 0, 0),
           WhenQuiescent(Timer("idle", 0, 0)),
           Timer("dead", 1, 1), Timer("dead", 2, 4)>>

Fired(w, name) ==
    [w EXCEPT !.fired = Append(@, <<name, clock>>),
              !.soon = @ \/ (name \notin {"msg", "idle"} /\ ~w.passive),
              !.idleEarly = @ \/ (name = "idle" /\ ~w.passive)]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action = <<"setup", "after">> -> Nothing([w EXCEPT !.passive = TRUE])
      [] action[1] = "task" /\ action[2] = "msg" ->
           CancelNamed(Nothing(Fired(w, "msg")), {"dead"})
      [] action[1] = "task" -> Nothing(Fired(w, action[2]))

Order == <<"msg", "idle", "early", "late", "first", "second">>

InDueOrder ==
    \A i \in DOMAIN world.fired : i <= Len(Order) /\ world.fired[i][1] = Order[i]

\* Only "late" may run after it is due.
OnTime ==
    \A i \in DOMAIN world.fired :
        LET name == world.fired[i][1]
            at == world.fired[i][2]
        IN CASE name \in {"msg", "idle"} -> at = 0
             [] name = "early" -> at = 1
             [] name = "late" -> at \in {1, 2}
             [] OTHER -> at = 2

AllRun == (Quiescent /\ tasks = <<>>) => Len(world.fired) = Len(Order)

\* A timer with a delay does not come between a commit and its passive effects,
\* and a 0-delay timer wrapped in WhenQuiescent waits for passive effects too.
NotBeforePassive == ~world.soon /\ ~world.idleEarly

\* Fails: shows that the late timer does slip (TimersLate.cfg).
NeverSlips == \A i \in DOMAIN world.fired : world.fired[i] # <<"late", 2>>
=============================================================================

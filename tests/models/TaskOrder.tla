----------------------------- MODULE TaskOrder ------------------------------
(***************************************************************************)
(* InOrder keeps tasks of one name in order, WhenQuiescent keeps a task    *)
(* from overtaking React; without them, neither holds (issue #75).         *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [passive |-> FALSE, got |-> <<>>, both |-> <<>>, other |-> 0,
          early |-> FALSE, bothEarly |-> FALSE, soon |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<LayoutEffect("start", <<>>), PassiveEffect("after", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Start == <<InOrder(Task("msg", 1)), InOrder(Task("other", 0)), InOrder(Task("msg", 2)),
           WhenQuiescent(InOrder(Task("both", 1))),
           InOrder(WhenQuiescent(Task("both", 2))),
           Task("zero", 0), WhenQuiescent(Task("idle", 0))>>

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, Start)
      [] action = <<"setup", "after">> -> Nothing([w EXCEPT !.passive = TRUE])
      [] action[1] = "task" /\ action[2] = "msg" ->
           Nothing([w EXCEPT !.got = Append(@, action[3])])
      [] action[1] = "task" /\ action[2] = "both" ->
           Nothing([w EXCEPT !.both = Append(@, action[3]),
                             !.bothEarly = @ \/ ~w.passive])
      [] action = <<"task", "other", 0>> ->
           Nothing([w EXCEPT !.other = Len(w.got) + 1])
      [] action = <<"task", "zero", 0>> ->
           Nothing([w EXCEPT !.soon = ~w.passive])
      [] action = <<"task", "idle", 0>> ->
           Nothing([w EXCEPT !.early = ~w.passive])

Messages == \A i \in DOMAIN world.got : world.got[i] = i
IdleWaits == ~world.early
Both == /\ \A i \in DOMAIN world.both : world.both[i] = i
        /\ ~world.bothEarly
\* These two fail: another name is not held back (TaskOrderOther.cfg), and an
\* unwrapped task overtakes the passive effects (TaskOrderDue.cfg).
OtherAfterFirst == world.other # 1
ZeroWaits == ~world.soon
=============================================================================

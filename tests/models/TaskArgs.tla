------------------------------ MODULE TaskArgs ------------------------------
(***************************************************************************)
(* Tasks of different names have args of different kinds, and one of them  *)
(* is cancelled (issue #125).                                              *)
(***************************************************************************)
EXTENDS React

\* TLC compares the fields of two records in the order in which it first read
\* their names, so this puts arg first: before it, name hides the fault.
IsUp(arg) == arg = "up"

App == Element("App", NoProps)
World == [cancelled |-> FALSE, dropped |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF ~state.started THEN {"start"}
                       ELSE IF ~w.cancelled THEN {"cancel"} ELSE {})

Hooks(type, props) == [started |-> FALSE]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "start">> ->
           Result(w, <<Set(ctx.self, "started", TRUE)>>,
                  <<Task("up", 1), Task("drop", <<1, "end", TRUE>>)>>)
      [] action = <<"event", "cancel">> ->
           Cancel(Nothing([w EXCEPT !.cancelled = TRUE]), {Task("up", 1)})
      [] action = <<"task", "up", 1>> -> Nothing(w)
      [] action = <<"task", "drop", <<1, "end", TRUE>>>> ->
           Nothing([w EXCEPT !.dropped = TRUE])

Named(name) == \E n \in DOMAIN tasks : tasks[n].name = name

\* Cancel gives up the task it names, and no other.
OnlyUpIsCancelled ==
    world.cancelled => ~Named("up") /\ (Named("drop") \/ world.dropped)
=============================================================================

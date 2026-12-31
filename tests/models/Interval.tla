------------------------------ MODULE Interval ------------------------------
(***************************************************************************)
(* setInterval: a timer that starts again. Without WithClock the model is  *)
(* finite, as only the time that is left is kept (issue #116).             *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [n |-> 0]

View(type, props, state, w) == Output(<<>>, <<PassiveEffect("start", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "start">> -> Result(w, <<>>, <<Timer("tick", 0, 3)>>)
      [] action = <<"cleanup", "start">> -> CancelNamed(Nothing(w), {"tick"})
      [] action[1] = "task" ->
           Result([w EXCEPT !.n = (@ + 1) % 3], <<>>, <<Timer("tick", 0, 3)>>)

OneTimer == status = "mounted" /\ passive = <<>> => Len(tasks) = 1
NoClock == clock = 0
=============================================================================

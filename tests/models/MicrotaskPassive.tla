-------------------------- MODULE MicrotaskPassive --------------------------
(***************************************************************************)
(* A microtask of a layout effect in a default render runs before its      *)
(* passive effects on React 19, and on either side of them on React 18.    *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [passive |-> FALSE, late |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<LayoutEffect("queue", <<>>), PassiveEffect("passive", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "queue">> -> Result(w, <<>>, <<Microtask("see", 0)>>)
      [] action = <<"setup", "passive">> -> Nothing([w EXCEPT !.passive = TRUE])
      [] action = <<"task", "see", 0>> -> Nothing([w EXCEPT !.late = w.passive])
      [] OTHER -> Nothing(w)

BeforePassive == ~world.late
=============================================================================

------------------------- MODULE ListenersUnmount --------------------------
(***************************************************************************)
(* A listener that is not removed when the root unmounts can still be      *)
(* fired by Env because Happen allows status # "new" (#127).               *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [unmounted |-> FALSE, fires |-> 0, afterUnmount |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("sub", <<>>)>>, {})

Hooks(type, props) == [none |-> FALSE]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "sub">> ->
           Result(w, <<Listen(ctx.self, "resize")>>, <<>>)
      [] action = <<"cleanup", "sub">> ->
           Nothing([w EXCEPT !.unmounted = TRUE])
      [] action = <<"event", "resize">> ->
           Nothing([w EXCEPT !.fires = @ + 1,
                             !.afterUnmount = @ \/ w.unmounted])
      [] OTHER -> Nothing(w)

Browser(w) ==
    IF w.fires < 1 THEN {Result(w, <<DispatchEvent("resize")>>, <<>>)} ELSE {}

Done == Quiescent /\ world.unmounted /\ world.afterUnmount /\ UNCHANGED vars
Run == Init /\ [][Next \/ Unmount \/ Done]_vars

\* Expected safety failure: the leaked listener fires after root Unmount.
NeverLate == ~world.afterUnmount
=============================================================================

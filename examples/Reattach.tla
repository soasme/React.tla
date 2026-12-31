------------------------------ MODULE Reattach ------------------------------
(***************************************************************************)
(* A ref callback that reports the node gone, unless another takes its     *)
(* place in the same commit (as @radix-ui/react-presence does):            *)
(*                                                                         *)
(*   const ref = (node) => {                                               *)
(*     attached.current = node;                                            *)
(*     if (!node) queueMicrotask(() => {                          // Fixed *)
(*       if (!attached.current) onGone();                                  *)
(*     });                                                                 *)
(*   };                                                                    *)
(*                                                                         *)
(* A new key replaces the node. Checking in the callback itself reports a  *)
(* node gone that is about to be replaced.                                 *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Box", NoProps)
World == [attached |-> FALSE, gone |-> FALSE]

View(type, props, state, w) ==
    Output(<<[Host(RefCallback("node", <<>>), <<>>) EXCEPT !.key = IF state.alt THEN "b" ELSE "a"]>>,
           <<>>, {"replace"})

Hooks(type, props) == [alt |-> FALSE]

Check(w) == IF w.attached THEN w ELSE [w EXCEPT !.gone = TRUE]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "replace">> ->
           Result(w, <<Set(ctx.self, "alt", ~ctx.state.alt)>>, <<>>)
      [] action = <<"setup", "node">> -> Nothing([w EXCEPT !.attached = TRUE])
      [] action = <<"cleanup", "node">> ->
           LET w1 == [w EXCEPT !.attached = FALSE]
           IN IF Fixed THEN Result(w1, <<>>, <<Microtask("check", 0)>>)
              ELSE Nothing(Check(w1))
      [] action[1] = "task" -> Nothing(Check(w))

\* The box always has a node on the screen, so it is never gone.
NeverGone == ~world.gone

Small == Bounded(3, 2)
=============================================================================

------------------------------ MODULE SaveGuard ------------------------------
(***************************************************************************)
(* A ref that guards against a double submit, a common idiom:              *)
(*                                                                          *)
(*   const saving = useRef(false)                                          *)
(*   const save = async () => {                                            *)
(*     if (saving.current) return                                          *)
(*     saving.current = true                                               *)
(*     await post()                  // rejects when offline               *)
(*     saving.current = false        // so this line is not reached        *)
(*   }                                                                      *)
(*                                                                          *)
(* After one failed save the button does nothing for as long as the        *)
(* component lives. Fixed = TRUE releases the guard in a `finally`.        *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Form", NoProps)
World == [online |-> TRUE]

View(type, props, state, w) == Output(<<>>, <<>>, {"save"})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "save">> ->
           IF ReadRef(ctx, "saving", FALSE) THEN Nothing(w)
           ELSE Result(w, <<SetRef(ctx.self, "saving", TRUE)>>, <<Task("post", 0)>>)
      [] action[1] = "task" ->
           IF w.online \/ Fixed
           THEN Result(w, <<SetRef(ctx.self, "saving", FALSE)>>, <<>>)
           ELSE Nothing(w)
      [] OTHER -> Nothing(w)

\* The network goes away, once.
Offline(w) == IF w.online THEN {Nothing([w EXCEPT !.online = FALSE])} ELSE {}

\* With no request in flight, the next click saves.
GuardReleased ==
    tasks = <<>> => \A p \in Instances("Form") : ~RefOf(p, "saving", FALSE)
=============================================================================

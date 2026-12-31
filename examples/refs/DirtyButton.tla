----------------------------- MODULE DirtyButton -----------------------------
(***************************************************************************)
(* A render that reads a ref, a common bug:                                *)
(*                                                                          *)
(*   const dirty = useRef(false)                                           *)
(*   return <>                                                             *)
(*     <input onChange={() => { dirty.current = true }} />                 *)
(*     <button disabled={!dirty.current}>Save</button>                     *)
(*   </>                                                                    *)
(*                                                                          *)
(* Writing a ref renders nothing, so the button stays disabled after the   *)
(* user typed. Fixed = TRUE keeps dirty in state.                          *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Form", NoProps)
World == [typed |-> FALSE]

View(type, props, state, w) ==
    IF type = "Form"
    THEN Output(<<Element("Save", [disabled |-> ~state.dirty])>>, <<>>, {"type"})
    ELSE Output(<<>>, <<>>, {})

\* state.dirty is dirty.current as the render read it, or the state itself.
Hooks(type, props) ==
    IF type # "Form" THEN [none |-> 0]
    ELSE IF Fixed THEN [dirty |-> FALSE]
    ELSE WithReads([none |-> 0], [dirty |-> FALSE])

Act(type, action, ctx, w) ==
    CASE action = <<"event", "type">> ->
           Result([w EXCEPT !.typed = TRUE],
                  IF Fixed THEN <<Set(ctx.self, "dirty", TRUE)>>
                  ELSE <<SetRef(ctx.self, "dirty", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

\* Once React is done, the button is enabled for what the user typed.
ButtonEnabled ==
    (Quiescent /\ world.typed) => \A p \in Instances("Save") : ~PropsOf(p).disabled
=============================================================================

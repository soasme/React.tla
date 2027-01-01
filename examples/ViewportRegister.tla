-------------------------- MODULE ViewportRegister ---------------------------
(***************************************************************************)
(* Modeled on @radix-ui/react-toast's Provider + Viewport ref callback     *)
(* (#113): Viewport registers its DOM id on App in the first commit's      *)
(* layout effects using ctx.root, with no hardcoded root path or gen.      *)
(*                                                                         *)
(* - Fixed = FALSE: Viewport omits clearing App's viewport on unmount, so  *)
(*   hiding Viewport leaves a stale id on App (ViewportMatchesMounted      *)
(*   fails).                                                               *)
(* - Fixed = TRUE: cleanup clears viewport to 0 on unmount.                *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.show
                  THEN <<KeyedElement("Viewport",
                                      IF state.vpId = 1 THEN "v1" ELSE "v2",
                                      [id |-> state.vpId])>>
                  ELSE <<>>,
                  <<>>,
                  CASE state.step = 0 -> {"swap"}
                    [] state.step = 1 -> {"hide"}
                    [] OTHER -> {})
      [] type = "Viewport" ->
           Output(<<Host(RefCallback("vp", <<>>), <<>>)>>, <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [show |-> TRUE, vpId |-> 1, step |-> 0, viewport |-> 0]
    ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "swap">> ->
           Result(w, <<Set(ctx.self, "vpId", 2), Set(ctx.self, "step", 1)>>, <<>>)
      [] type = "App" /\ action = <<"event", "hide">> ->
           Result(w, <<Set(ctx.self, "show", FALSE), Set(ctx.self, "step", 2)>>, <<>>)
      [] type = "Viewport" /\ action = <<"setup", "vp">> ->
           Result(w, <<Set(ctx.root, "viewport", ctx.props.id)>>, <<>>)
      [] type = "Viewport" /\ action = <<"cleanup", "vp">> ->
           IF Fixed THEN Result(w, <<Set(ctx.root, "viewport", 0)>>, <<>>)
           ELSE Nothing(w)
      [] OTHER -> Nothing(w)

ViewportMatchesMounted ==
    Quiescent =>
        \A a \in Instances("App") :
            StateOf(a).viewport = (IF StateOf(a).show THEN StateOf(a).vpId ELSE 0)
=============================================================================

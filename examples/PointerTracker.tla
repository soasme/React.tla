--------------------------- MODULE PointerTracker ---------------------------
(***************************************************************************)
(* A component that measures its element bounds in an effect and reads     *)
(* them in both a discrete click handler and a continuous pointermove      *)
(* handler (#83).                                                          *)
(*                                                                         *)
(* - Fixed = FALSE: bounds are measured in useEffect. Under                *)
(*   EventsAfterPassive, a discrete click always waits for the passive     *)
(*   effect to flush, while a continuous move handler can still fire in    *)
(*   the gap between commit and passive flush and read uninitialized       *)
(*   bounds (NoStaleBounds fails).                                         *)
(* - Fixed = TRUE: bounds are measured in useLayoutEffect, so both         *)
(*   handlers always see the committed size.                               *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == EventsAfterPassive(Element("App", NoProps))

World == [stale |-> FALSE, resized |-> FALSE, moved |-> FALSE, clicked |-> FALSE]

MeasureEffect(size) ==
    IF Fixed THEN LayoutEffect("measure", <<size>>)
    ELSE PassiveEffect("measure", <<size>>)

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Tracker", [size |-> state.size])>>,
                <<PassiveEffect("init", <<>>)>>,
                {})
    ELSE WithContinuousEvents(
            Output(<<>>, <<MeasureEffect(props.size)>>, {"click"}),
            {"move"})

Hooks(type, props) ==
    IF type = "App" THEN [size |-> 1] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"setup", "init">> ->
           IF w.resized THEN Nothing(w)
           ELSE Result([w EXCEPT !.resized = TRUE], <<>>, <<Task("resize", 0)>>)
      [] type = "App" /\ action = <<"task", "resize", 0>> ->
           Result(w, <<Set(ctx.self, "size", 2)>>, <<>>)
      [] type = "Tracker" /\ action = <<"setup", "measure">> ->
           Result(w, <<SetRef(ctx.self, "bounds", ctx.props.size)>>, <<>>)
      [] type = "Tracker" /\ action = <<"event", "click">> ->
           LET bounds == ReadRef(ctx, "bounds", 0)
           IN Nothing([w EXCEPT !.clicked = TRUE,
                                !.stale = @ \/ (bounds # ctx.props.size)])
      [] type = "Tracker" /\ action = <<"event", "move">> ->
           LET bounds == ReadRef(ctx, "bounds", 0)
           IN Nothing([w EXCEPT !.moved = TRUE,
                                !.stale = @ \/ (bounds # ctx.props.size)])
      [] OTHER -> Nothing(w)

NoStaleBounds == ~world.stale
=============================================================================

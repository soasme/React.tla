---------------------------- MODULE ControlledPick ----------------------------
(***************************************************************************)
(* Modeled on downshift's controlled selection gap (#87), without a        *)
(* counter in world or an ACTION_CONSTRAINT.                               *)
(*                                                                         *)
(* Picking updates `picked`; a passive effect mirrors `picked` into the    *)
(* controlled `sel` value.                                                 *)
(* - Quiet = FALSE: a second pick lands before the effect updates `sel`    *)
(*   (ParentSyncedBeforePick fails).                                       *)
(* - Quiet = TRUE: EventsWhenQuiescent holds events until Quiescent, so    *)
(*   every pick sees `sel = picked`.                                       *)
(***************************************************************************)
EXTENDS React

CONSTANT Quiet

App == IF Quiet THEN EventsWhenQuiescent(Element("Combo", NoProps))
       ELSE Element("Combo", NoProps)

World == [overlap |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("notify", <<state.picked>>)>>,
           IF state.clicks < 2 THEN {"pick1", "pick2"} ELSE {})

Hooks(type, props) == [picked |-> 0, sel |-> 0, clicks |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "pick1">> ->
           Result([w EXCEPT !.overlap = @ \/ (ctx.state.picked # ctx.state.sel)],
                  <<Set(ctx.self, "picked", 1),
                    Set(ctx.self, "clicks", ctx.state.clicks + 1)>>, <<>>)
      [] action = <<"event", "pick2">> ->
           Result([w EXCEPT !.overlap = @ \/ (ctx.state.picked # ctx.state.sel)],
                  <<Set(ctx.self, "picked", 2),
                    Set(ctx.self, "clicks", ctx.state.clicks + 1)>>, <<>>)
      [] action = <<"setup", "notify">> ->
           IF ctx.state.picked # ctx.state.sel
           THEN Result(w, <<Set(ctx.self, "sel", ctx.state.picked)>>, <<>>)
           ELSE Nothing(w)
      [] OTHER -> Nothing(w)

ParentSyncedBeforePick == ~world.overlap
=============================================================================

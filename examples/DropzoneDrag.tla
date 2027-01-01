---------------------------- MODULE DropzoneDrag ----------------------------
(***************************************************************************)
(* Modeled on react-dropzone 20.2.3 (#91): drag events are offered via     *)
(* WithEvents only while the world has one pending, without waiting for a  *)
(* render or keeping every event name always on offer.                     *)
(*                                                                         *)
(* "enter" starts an async file read task that sets state.drag to TRUE.    *)
(* - Fixed = FALSE: "leave" or "drop" clears drag without cancelling the   *)
(*   read, so it can finish later and violate NoPhantomDrag.               *)
(* - Fixed = TRUE: "leave" and "drop" cancel the in-flight read task.      *)
(***************************************************************************)
EXTENDS React

CONSTANTS Fixed, MaxMoves

App == Element("Zone", NoProps)

World == [cursor |-> "out", pending |-> "", moves |-> 0, run |-> 0, wasted |-> FALSE]

View(type, props, state, w) ==
    WithEvents(Output(<<>>, <<>>, {}), "zoneEvents")

Hooks(type, props) == [drag |-> FALSE]

Updaters(fn, w, ctx) ==
    IF fn = "zoneEvents" /\ w.pending # "" THEN {w.pending} ELSE {}

Act(type, action, ctx, w) ==
    CASE action = <<"event", "enter">> ->
           IF w.pending # "enter"
           THEN Nothing([w EXCEPT !.wasted = TRUE])
           ELSE Result([w EXCEPT !.pending = "", !.run = @ + 1],
                       <<>>, <<Task("read", w.run + 1)>>)
      [] action \in {<<"event", "leave">>, <<"event", "drop">>} ->
           IF w.pending # action[2]
           THEN Nothing([w EXCEPT !.wasted = TRUE])
           ELSE LET r == Result([w EXCEPT !.pending = ""],
                                <<Set(ctx.self, "drag", FALSE)>>, <<>>)
                IN IF Fixed THEN CancelNamed(r, {"read"}) ELSE r
      [] action[1] = "task" /\ action[2] = "read" ->
           Result(w, <<Set(ctx.self, "drag", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

Changes(w) ==
    IF w.pending # "" \/ w.moves >= MaxMoves THEN {}
    ELSE IF w.cursor = "out"
    THEN {Nothing([w EXCEPT !.cursor = "in", !.pending = "enter", !.moves = @ + 1])}
    ELSE {Nothing([w EXCEPT !.cursor = "out", !.pending = "leave", !.moves = @ + 1]),
          Nothing([w EXCEPT !.cursor = "out", !.pending = "drop", !.moves = @ + 1])}

NoWastedDispatch == ~world.wasted

OffersOnlyPending ==
    \A p \in Instances("Zone") :
        EventsOf(p) = (IF world.pending # "" THEN {world.pending} ELSE {})

NoPhantomDrag ==
    (Quiescent /\ tasks = <<>> /\ world.cursor = "out" /\ world.pending = "") =>
        \A p \in Instances("Zone") : ~StateOf(p).drag
=============================================================================

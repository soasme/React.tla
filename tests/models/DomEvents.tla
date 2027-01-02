------------------------------ MODULE DomEvents -------------------------------
(***************************************************************************)
(* DomEvents(steps): the browser dispatches handler events in order, each  *)
(* after the render of the one before, with nothing else of the browser in *)
(* between.                                                                *)
(*                                                                         *)
(* The first sequence is enter, then leave, on the zone. The handler of    *)
(* leave reads the state that enter's render committed. A tick of the      *)
(* browser is offered all the time, and a task starts with the sequence:   *)
(* neither may come between the two. The second sequence hides the zone,  *)
(* and then leaves it: the event is                                        *)
(* dropped, as the zone is gone. The handlers are always on screen, so one *)
(* does something only while `armed`: the browser sends an event only when *)
(* there is one to send.                                                   *)
(*                                                                         *)
(* DomEventsUnmount.cfg also lets the root unmount: that does not come     *)
(* between enter and leave either.                                         *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)

World == [armed |-> FALSE, app |-> NoInstance, zone |-> NoInstance, sent |-> 0,
          between |-> FALSE, tickBetween |-> FALSE, ticks |-> 0,
          leaves |-> 0, leaveSaw |-> {}, goneBetween |-> FALSE]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Zone", NoProps) ELSE Hole>>,
                <<LayoutEffect("reg", <<>>)>>, {"hide"})
    ELSE Output(<<>>, <<LayoutEffect("reg", <<>>)>>, {"enter", "leave"})

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE] ELSE [n |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "reg">> ->
           Nothing(IF type = "App" THEN [w EXCEPT !.app = ctx.self]
                   ELSE [w EXCEPT !.zone = ctx.self])
      [] action[1] = "event" /\ ~w.armed -> Nothing(w)
      [] action = <<"event", "hide">> ->
           Result([w EXCEPT !.armed = FALSE], <<Set(ctx.self, "open", FALSE)>>, <<>>)
      [] action = <<"event", "enter">> ->
           Result([w EXCEPT !.between = TRUE],
                  <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<>>)
      [] action = <<"event", "leave">> ->
           Nothing([w EXCEPT !.armed = FALSE, !.between = FALSE, !.leaves = @ + 1,
                             !.leaveSaw = @ \cup {ctx.state.n}])
      [] action = <<"cleanup", "reg">> ->
           Nothing([w EXCEPT !.goneBetween = @ \/ w.between])
      [] action = <<"task", "late", 0>> ->
           Nothing([w EXCEPT !.tickBetween = @ \/ w.between])
      [] OTHER -> Nothing(w)

Unmounting == Init /\ [][Next \/ Unmount]_vars

Deliver(w) ==
    LET tick == Result([w EXCEPT !.ticks = @ + 1,
                                 !.tickBetween = @ \/ w.between], <<>>, <<>>)
    IN (IF w.zone # NoInstance /\ w.sent = 0
        THEN {Result([w EXCEPT !.sent = 1, !.armed = TRUE], <<>>,
                     <<DomEvents(<<DomEvent(w.zone, "enter"),
                                   DomEvent(w.zone, "leave")>>),
                       Task("late", 0)>>)}
        ELSE {})
       \cup
       (IF w.sent = 1 /\ ~w.between
        THEN {Result([w EXCEPT !.sent = 2, !.armed = TRUE], <<>>,
                     <<DomEvents(<<DomEvent(w.app, "hide"),
                                   DomEvent(w.zone, "leave")>>)>>)}
        ELSE {})
       \cup (IF w.ticks < 2 THEN {tick} ELSE {})

\* The handler of leave sees the state that the render after enter committed.
LeaveSeesEnter == world.leaveSaw \subseteq {1}

\* No tick of the browser comes between enter and leave.
NothingBetween == ~world.tickBetween

\* The root does not unmount between enter and leave.
NotUnmountedBetween == ~world.goneBetween

\* Only the first leave is delivered: the zone is gone for the second.
DroppedLeave == world.leaves <= 1

\* This fails, which shows that both sequences and the ticks can all happen.
NotAllDone == ~(world.sent = 2 /\ world.ticks = 2 /\ world.leaves = 1)
=============================================================================

---------------------------- MODULE CrossTabIdle ----------------------------
(***************************************************************************)
(* Modeled on react-idle-timer's crossTab (#115): Tab("B") posts "ACTIVE"  *)
(* to Tab("A") on a BroadcastChannel, delivered later to Tab("A") with its *)
(* own ctx and live refs.                                                  *)
(*                                                                         *)
(* - Fixed = FALSE: Tab("A") records active without cancelling its idle    *)
(*   timer, so the timer can still fire after "ACTIVE" is received.        *)
(* - Fixed = TRUE: Tab("A") cancels its own "idle" timer on receipt.       *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == EventsWhenQuiescent(Element("App", NoProps))

World == [tabA |-> NoInstance, sent |-> FALSE, gotActive |-> FALSE,
          idleAfterActive |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("Tab", [id |-> "A"]),
                    Element("Tab", [id |-> "B"])>>, <<>>, {})
      [] type = "Tab" ->
           Output(<<>>,
                  IF props.id = "A"
                  THEN <<LayoutEffect("reg", <<>>), PassiveEffect("start", <<>>)>>
                  ELSE <<>>,
                  IF props.id = "B" THEN {"activity"} ELSE {})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "Tab"
    THEN CASE action = <<"setup", "reg">> ->
                Nothing([w EXCEPT !.tabA = ctx.self])
           [] action = <<"setup", "start">> ->
                Result(w, <<>>, <<Timer("idle", 0, 1)>>)
           [] action = <<"event", "activity">> ->
                IF ~w.sent /\ w.tabA # NoInstance
                THEN Result([w EXCEPT !.sent = TRUE], <<>>,
                            <<PostMessage("crossTab", w.tabA, "ACTIVE")>>)
                ELSE Nothing(w)
           [] action = <<"message", "crossTab", "ACTIVE">> ->
                LET r == Result([w EXCEPT !.gotActive = TRUE],
                                <<SetRef(ctx.self, "active", TRUE)>>, <<>>)
                IN IF Fixed THEN CancelNamed(r, {"idle"}) ELSE r
           [] action = <<"task", "idle", 0>> ->
                Nothing([w EXCEPT !.idleAfterActive = @ \/ w.gotActive])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

NoIdleAfterActive == ~world.idleAfterActive
=============================================================================

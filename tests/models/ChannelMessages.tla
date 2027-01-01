-------------------------- MODULE ChannelMessages ---------------------------
(***************************************************************************)
(* PostMessage(channel, to, message) and IsMessage(task) (#115).           *)
(*                                                                         *)
(* Tab("A") posts two messages (1, then 2) to Tab("B") on channel "bc".    *)
(* Tab("B") verifies FIFO order, updates its own ref "last", cancels its   *)
(* own in-flight "slow" task when message 1 arrives, and drops messages    *)
(* silently if App unmounts Tab("B") first.                                *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)

World == [tabA |-> NoInstance, tabB |-> NoInstance, bMounted |-> FALSE,
          sent |-> FALSE, got |-> <<>>, got1 |-> FALSE,
          outOfOrder |-> FALSE, deliveredAfterUnmount |-> FALSE,
          slowRanAfter1 |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("Tab", [id |-> "A"]),
                    IF state.showB THEN Element("Tab", [id |-> "B"]) ELSE Hole>>,
                  <<>>,
                  IF state.showB THEN {"unmountB"} ELSE {})
      [] type = "Tab" ->
           Output(<<>>,
                  <<LayoutEffect("reg", <<>>)>>,
                  IF props.id = "A" THEN {"sendTwo"} ELSE {})

Hooks(type, props) ==
    IF type = "App" THEN [showB |-> TRUE] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN IF action = <<"event", "unmountB">> /\ ctx.state.showB
         THEN Result(w, <<Set(ctx.self, "showB", FALSE)>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "Tab"
    THEN CASE action = <<"setup", "reg">> ->
                IF ctx.props.id = "A"
                THEN Nothing([w EXCEPT !.tabA = ctx.self])
                ELSE Result([w EXCEPT !.tabB = ctx.self, !.bMounted = TRUE],
                            <<>>, <<Task("slow", 0)>>)
           [] action = <<"cleanup", "reg">> ->
                Nothing(IF ctx.props.id = "B"
                        THEN [w EXCEPT !.bMounted = FALSE]
                        ELSE w)
           [] action = <<"event", "sendTwo">> ->
                IF ~w.sent /\ w.tabB # NoInstance
                THEN Result([w EXCEPT !.sent = TRUE], <<>>,
                            <<PostMessage("bc", w.tabB, 1),
                              PostMessage("bc", w.tabB, 2)>>)
                ELSE Nothing(w)
           [] action[1] = "message" /\ action[2] = "bc" ->
                LET msg == action[3]
                    last == ReadRef(ctx, "last", 0)
                    w1 == [w EXCEPT
                             !.deliveredAfterUnmount = @ \/ ~w.bMounted,
                             !.outOfOrder = @ \/ (msg # last + 1),
                             !.got = Append(@, msg),
                             !.got1 = @ \/ (msg = 1)]
                    r == Result(w1, <<SetRef(ctx.self, "last", msg)>>, <<>>)
                IN IF msg = 1 THEN CancelNamed(r, {"slow"}) ELSE r
           [] action = <<"task", "slow", 0>> ->
                Nothing([w EXCEPT !.slowRanAfter1 = @ \/ w.got1])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

FifoOrder ==
    ~world.outOfOrder /\ (world.got \in {<<>>, <<1>>, <<1, 2>>})

DroppedAfterUnmount == ~world.deliveredAfterUnmount

OwnRefMatchesGot ==
    \A p \in Instances("Tab") :
        PropsOf(p).id = "B" => RefOf(p, "last", 0) = Len(world.got)

ReceiverCancelledOwnTask == ~world.slowRanAfter1
=============================================================================

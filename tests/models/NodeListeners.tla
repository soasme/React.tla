--------------------------- MODULE NodeListeners ----------------------------
(***************************************************************************)
(* ListenOn, UnlistenOn, DispatchEventOn and ListenersOn (#114).           *)
(*                                                                         *)
(* Viewport dispatches a CustomEvent("pause") on node 99 (unused) and on   *)
(* its current node id (1, then 2 after "swap"). Both Toast instances      *)
(* listen on that node and update their own refs synchronously in order;   *)
(* WindowWatcher listens with plain Listen(self, "pause") and must never   *)
(* receive the node-scoped event.                                          *)
(***************************************************************************)
EXTENDS React

App == EventsWhenQuiescent(Element("Root", NoProps))

World == [count |-> 0, cur |-> <<>>, wrongWindow |-> FALSE]

View(type, props, state, w) ==
    CASE type = "Root" ->
           Output(<<Element("Viewport", [vp |-> state.vp]),
                    Element("Toast", [id |-> "T1", vp |-> state.vp]),
                    Element("Toast", [id |-> "T2", vp |-> state.vp]),
                    Element("WindowWatcher", NoProps)>>,
                  <<>>,
                  IF state.vp = 1 THEN {"swap"} ELSE {})
      [] type = "Viewport" ->
           Output(<<>>, <<>>, IF w.count < 2 THEN {"trigger"} ELSE {})
      [] type = "Toast" ->
           Output(<<>>, <<PassiveEffect("listen", <<props.vp>>)>>, {})
      [] type = "WindowWatcher" ->
           Output(<<>>, <<PassiveEffect("win", <<>>)>>, {})

Hooks(type, props) ==
    IF type = "Root" THEN [vp |-> 1] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "Root"
    THEN IF action = <<"event", "swap">>
         THEN Result(w, <<Set(ctx.self, "vp", 2)>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "Viewport"
    THEN IF action = <<"event", "trigger">> /\ w.count < 2
         THEN Result([w EXCEPT !.cur = <<>>, !.count = @ + 1],
                     <<DispatchEventOn(99, "pause"),
                       DispatchEventOn(ctx.props.vp, "pause")>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "Toast"
    THEN CASE action = <<"setup", "listen">> ->
                Result(w, <<ListenOn(ctx.self, ctx.props.vp, "pause")>>, <<>>)
           [] action = <<"cleanup", "listen">> ->
                Result(w, <<UnlistenOn(ctx.self, ctx.props.vp, "pause")>>, <<>>)
           [] action = <<"event", "pause">> ->
                LET rem == ReadRef(ctx, "rem", 10)
                IN Result([w EXCEPT !.cur = Append(@, ctx.props.id)],
                          <<SetRef(ctx.self, "rem", rem - 1)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE IF type = "WindowWatcher"
    THEN CASE action = <<"setup", "win">> ->
                Result(w, <<Listen(ctx.self, "pause")>>, <<>>)
           [] action = <<"cleanup", "win">> ->
                Result(w, <<Unlisten(ctx.self, "pause")>>, <<>>)
           [] action = <<"event", "pause">> ->
                Nothing([w EXCEPT !.wrongWindow = TRUE])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

WindowNeverHit == ~world.wrongWindow

OrderPreserved ==
    /\ world.count = 0 => world.cur = <<>>
    /\ world.count > 0 => world.cur = <<"T1", "T2">>

OwnRefsUpdated ==
    \A p \in Instances("Toast") : RefOf(p, "rem", 10) = 10 - world.count

ListenersMatchNode ==
    Quiescent =>
        /\ Len(ListenersOn(StateOf(RootPath).vp, "pause")) = 2
        /\ ListenersOn(99, "pause") = <<>>
        /\ StateOf(RootPath).vp = 2 => ListenersOn(1, "pause") = <<>>
=============================================================================

----------------------------- MODULE ToastPause -----------------------------
(***************************************************************************)
(* Modeled on @radix-ui/react-toast 1.3.8 (#114): Viewport dispatches a    *)
(* CustomEvent("pause") on its DOM node, reaching every attached Toast     *)
(* synchronously in one step, each updating its own ref in order.          *)
(*                                                                         *)
(* - Fixed = FALSE: Toast omits props.vp from its listener effect deps,    *)
(*   so after Viewport remounts (1 -> 2), Toast stays attached to node 1   *)
(*   and misses the pause event on node 2.                                 *)
(* - Fixed = TRUE: Toast depends on <<props.vp>>, cleaning up node 1 and   *)
(*   attaching to node 2.                                                  *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == EventsWhenQuiescent(Element("Root", NoProps))

World == [dispatchedOn |-> 0, order |-> <<>>]

View(type, props, state, w) ==
    CASE type = "Root" ->
           Output(<<Element("Viewport", [vp |-> state.vp]),
                    Element("Toast", [id |-> "T1", vp |-> state.vp]),
                    Element("Toast", [id |-> "T2", vp |-> state.vp])>>,
                  <<>>,
                  IF state.vp = 1 THEN {"remount"} ELSE {})
      [] type = "Viewport" ->
           Output(<<>>, <<>>, IF w.dispatchedOn # props.vp THEN {"pause"} ELSE {})
      [] type = "Toast" ->
           Output(<<>>,
                  <<PassiveEffect("listen", IF Fixed THEN <<props.vp>> ELSE <<>>)>>,
                  {})

Hooks(type, props) ==
    IF type = "Root" THEN [vp |-> 1] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "Root"
    THEN IF action = <<"event", "remount">>
         THEN Result(w, <<Set(ctx.self, "vp", 2)>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "Viewport"
    THEN IF action = <<"event", "pause">> /\ w.dispatchedOn # ctx.props.vp
         THEN Result([w EXCEPT !.dispatchedOn = ctx.props.vp, !.order = <<>>],
                     <<DispatchEventOn(ctx.props.vp, "pause")>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "Toast"
    THEN CASE action = <<"setup", "listen">> ->
                Result(w, <<ListenOn(ctx.self, ctx.props.vp, "pause")>>, <<>>)
           [] action = <<"cleanup", "listen">> ->
                Result(w, <<UnlistenOn(ctx.self, ctx.props.vp, "pause")>>, <<>>)
           [] action = <<"event", "pause">> ->
                Result([w EXCEPT !.order = Append(@, ctx.props.id)],
                       <<SetRef(ctx.self, "pausedOn", ctx.props.vp)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

AllToastsPaused ==
    (Quiescent /\ world.dispatchedOn = StateOf(RootPath).vp) =>
        \A p \in Instances("Toast") : RefOf(p, "pausedOn", 0) = StateOf(RootPath).vp

NoStaleNodeListeners ==
    Quiescent => (StateOf(RootPath).vp = 2 => ListenersOn(1, "pause") = <<>>)

PausedInOrder ==
    /\ world.dispatchedOn = 0 => world.order = <<>>
    /\ world.dispatchedOn > 0 => world.order = <<"T1", "T2">>
=============================================================================

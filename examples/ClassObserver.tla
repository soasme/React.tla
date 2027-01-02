---------------------------- MODULE ClassObserver ----------------------------
(***************************************************************************)
(* A class component that attaches an observer in a stable ref callback    *)
(* (ref={this.handleNode}) and schedules a Task on mount, reading live     *)
(* this.props at call time (#111, #80).                                    *)
(*                                                                         *)
(* - Fixed = FALSE:                                                        *)
(*   1. On unmount, handleNode(null) guards unobserve with ~this.props.skip*)
(*      — reading live skip = TRUE after the parent flips it leaks the     *)
(*      observer (NoLeakedObserver fails).                                 *)
(*   2. componentWillUnmount forgets to cancel Task("check", 0) — reading  *)
(*      live active = TRUE after unmount reports late (NoLateReport fails).*)
(* - Fixed = TRUE: handleNode(null) always unobserves and                  *)
(*   componentWillUnmount cancels Task("check", 0).                        *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)

World == [observed |-> FALSE, unmounted |-> FALSE, lateReport |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.open
                  THEN <<Element("Observer", [skip |-> state.skip, active |-> state.active])>>
                  ELSE <<>>,
                  <<>>,
                  IF state.open
                  THEN (IF ~state.skip THEN {"skip"} ELSE {})
                       \cup (IF ~state.active THEN {"activate"} ELSE {})
                       \cup {"close"}
                  ELSE {})
      [] type = "Observer" ->
           Output(<<Host(RefCallback("node", <<>>), <<>>)>>, <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE, skip |-> FALSE, active |-> FALSE]
      [] type = "Observer" ->
           ClassState([none |-> 0], {"componentDidMount", "componentWillUnmount"})
      [] OTHER -> [none |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "skip">> ->
           Result(w, <<Set(ctx.self, "skip", TRUE)>>, <<>>)
      [] type = "App" /\ action = <<"event", "activate">> ->
           Result(w, <<Set(ctx.self, "active", TRUE)>>, <<>>)
      [] type = "App" /\ action = <<"event", "close">> ->
           Result(w, <<Set(ctx.self, "open", FALSE)>>, <<>>)
      [] type = "Observer" /\ action = <<"setup", "node">> ->
           Nothing([w EXCEPT !.observed = TRUE])
      [] type = "Observer" /\ action = <<"cleanup", "node">> ->
           IF Fixed \/ ~ctx.props.skip
           THEN Nothing([w EXCEPT !.observed = FALSE])
           ELSE Nothing(w)
      [] type = "Observer" /\ action = <<"componentDidMount">> ->
           IF ReadRef(ctx, "started", FALSE) THEN Nothing(w)
           ELSE Result(w, <<SetRef(ctx.self, "started", TRUE)>>, <<Task("check", 0)>>)
      [] type = "Observer" /\ action = <<"componentWillUnmount">> ->
           LET w1 == [w EXCEPT !.unmounted = TRUE]
           IN IF Fixed THEN Cancel(Nothing(w1), {Task("check", 0)})
              ELSE Nothing(w1)
      [] type = "Observer" /\ action = <<"task", "check", 0>> ->
           Nothing([w EXCEPT !.lateReport = @ \/ (w.unmounted /\ ctx.props.active)])
      [] OTHER -> Nothing(w)

NoLeakedObserver == (Quiescent /\ world.unmounted) => ~world.observed
NoLateReport == ~world.lateReport
=============================================================================

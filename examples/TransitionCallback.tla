-------------------------- MODULE TransitionCallback ---------------------------
(***************************************************************************)
(* Modeled on react-transition-group's Transition using                    *)
(* this.setState({ status }, callback) via WithCallback (#66).             *)
(*                                                                         *)
(* When `in` turns TRUE, componentDidUpdate sets status = "entering" with  *)
(* callback <<"enter", nextGen>>, which schedules Timer("done", gen, 1) to *)
(* move status to "entered".                                               *)
(*                                                                         *)
(* Fixed = FALSE: toggling `in` back to FALSE does not cancel the pending  *)
(* enter callback/timer, so status ends up "entered" while in = FALSE      *)
(* (StatusMatchesIn fails).                                                *)
(* Fixed = TRUE: tracks the active callback generation in a ref and        *)
(* cancels pending timers on exit, ignoring stale callbacks and timers.    *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Transition", [in |-> state.in])>>, <<>>, {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [in |-> FALSE, step |-> 0]
    ELSE ClassState([status |-> "exited", gen |-> 0],
                    {"componentDidUpdate", "componentWillUnmount"})

Act(type, action, ctx, w) ==
    CASE type = "Transition" /\ action[1] = "componentDidUpdate" ->
           LET prevIn == action[2].in
           IN IF ~prevIn /\ ctx.props.in
              THEN LET next == ctx.state.gen + 1
                       ups == <<WithCallback(Set(ctx.self, "status", "entering"),
                                             <<"enter", next>>),
                                Set(ctx.self, "gen", next)>>
                              \o (IF Fixed THEN <<SetRef(ctx.self, "active", next)>> ELSE <<>>)
                   IN Result(w, ups, <<>>)
              ELSE IF prevIn /\ ~ctx.props.in
              THEN LET base == Result(w, <<Set(ctx.self, "status", "exiting")>>
                                         \o (IF Fixed THEN <<SetRef(ctx.self, "active", 0)>> ELSE <<>>),
                                      <<>>)
                   IN IF Fixed THEN CancelNamed(base, {"done"}) ELSE base
              ELSE Nothing(w)
      [] type = "Transition" /\ action[1] = "componentWillUnmount" ->
           IF Fixed THEN CancelNamed(Nothing(w), {"done"}) ELSE Nothing(w)
      [] type = "Transition" /\ action[1] = "setStateCallback" /\ action[2][1] = "enter" ->
           LET g == action[2][2]
           IN IF ~Fixed \/ (ReadRef(ctx, "active", 0) = g /\ ctx.props.in)
              THEN Result(w, <<>>, <<Timer("done", g, 1)>>)
              ELSE Nothing(w)
      [] type = "Transition" /\ action[1] = "task" /\ action[2] = "done" ->
           LET g == action[3]
           IN IF ~Fixed \/ ReadRef(ctx, "active", 0) = g
              THEN Result(w, <<Set(ctx.self, "status", "entered")>>, <<>>)
              ELSE Nothing(w)
      [] OTHER -> Nothing(w)

\* App toggles `in`: FALSE -> TRUE -> FALSE (at step 0 -> 1 -> 2).
ToggleIn ==
    \E p \in Instances("App") :
        LET st == StateOf(p)
        IN /\ st.step < 2
           /\ Happen(Result(world,
                            <<Set([path |-> p, gen |-> tree[p].gen], "in", ~st.in),
                              Set([path |-> p, gen |-> tree[p].gen], "step", st.step + 1)>>,
                            <<>>))

Run == Init /\ [][Next \/ ToggleIn]_vars

StatusMatchesIn ==
    (Quiescent /\ tasks = <<>>) =>
        \A a \in Instances("App") :
            ~StateOf(a).in =>
                \A t \in Instances("Transition") : StateOf(t).status # "entered"
=============================================================================

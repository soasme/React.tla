------------------------- MODULE PassiveBeforeEvent -------------------------
(***************************************************************************)
(* EventsAfterPassive(element) holds discrete events (Dispatch, SubmitForm,*)
(* and Discrete in Env) until pending passive effects flush (#83), while   *)
(* still allowing continuous events (WithContinuousEvents) and plain Env   *)
(* steps in the gap. By default (without EventsAfterPassive), discrete and *)
(* continuous events may run between a non-sync commit and its passive     *)
(* effects, as in React 18 and 19. No event runs between a sync commit and *)
(* its passive effects.                                                    *)
(***************************************************************************)
EXTENDS React

CONSTANT Mode

Inner ==
    IF Mode \in {"afterPassive", "afterPassive18"}
    THEN WithClock(1, EventsAfterPassive(WithTasks(<<Task("boot", 0)>>, Element("App", NoProps))))
    ELSE IF Mode = "continuous"
    THEN EventsAfterPassive(Element("App", NoProps))
    ELSE Element("App", NoProps)

App == Inner

\* committed is bumped by LayoutEffect; applied is bumped by PassiveEffect.
\* While committed # applied, passive effects for the latest commit are pending.
World == [committed |-> -1, applied |-> -1, sawGap |-> FALSE, sawSyncGap |-> FALSE,
          sawDiscrete |-> FALSE, sawSubmit |-> FALSE, sawMove |-> FALSE,
          submits |-> 0, ext |-> FALSE, moved |-> FALSE, triggered |-> FALSE,
          booted |-> FALSE]

Children == IF Mode = "afterPassive" THEN <<Form("f", <<>>)>> ELSE <<>>

Effects(state) ==
    <<LayoutEffect("l", <<state.n>>), PassiveEffect("p", <<state.n>>)>>

Events(state) ==
    CASE Mode \in {"afterPassive", "afterPassive18"} -> {"click"}
      [] Mode = "default" -> {"click"}
      [] Mode = "continuous" -> {}
      [] Mode = "sync" -> IF state.n = 0 THEN {"go"} ELSE {"click"}

View(type, props, state, w) ==
    LET base == Output(Children, Effects(state), Events(state))
    IN IF Mode \in {"continuous", "sync"}
       THEN WithContinuousEvents(base, {"move"})
       ELSE base

Hooks(type, props) == [n |-> 0]

CheckGap(w) ==
    [w EXCEPT !.sawGap = @ \/ (w.committed # w.applied),
              !.sawSyncGap = @ \/ (Mode = "sync" /\ w.committed = 1 /\ w.applied # 1)]

Act(type, action, ctx, w) ==
    CASE type = "$world" /\ action = <<"task", "boot", 0>> ->
           Nothing([w EXCEPT !.booted = TRUE])
      [] action = <<"setup", "l">> ->
           Nothing([w EXCEPT !.committed = ctx.state.n])
      [] action = <<"setup", "p">> ->
           LET w1 == [w EXCEPT !.applied = ctx.state.n]
           IN IF Mode \in {"afterPassive", "afterPassive18"} /\ ctx.state.n = 0 /\ ~w.triggered
              THEN Result([w1 EXCEPT !.triggered = TRUE], <<>>, <<Task("bump", 0)>>)
              ELSE Nothing(w1)
      [] action = <<"task", "bump", 0>> ->
           Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action = <<"event", "go">> ->
           Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action = <<"event", "click">> ->
           Nothing([CheckGap(w) EXCEPT !.sawDiscrete = TRUE])
      [] action = <<"submit", "f">> ->
           Nothing([CheckGap(w) EXCEPT !.sawSubmit = TRUE, !.submits = @ + 1])
      [] action = <<"event", "move">> ->
           Nothing([CheckGap(w) EXCEPT !.sawMove = TRUE, !.moved = TRUE])
      [] OTHER -> Nothing(w)

Changes(w) ==
    IF Mode \in {"afterPassive", "afterPassive18"} /\ ~w.ext
    THEN {Discrete(Nothing([CheckGap(w) EXCEPT !.ext = TRUE]))}
    ELSE {}

Small == world.submits <= 1
NoGap == ~world.sawGap
NoSyncGap == ~world.sawSyncGap
BootTaskStillRuns == (Quiescent /\ tasks = <<>>) => world.booted
=============================================================================

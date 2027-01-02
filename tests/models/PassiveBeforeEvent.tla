------------------------- MODULE PassiveBeforeEvent -------------------------
(***************************************************************************)
(* Passive effects flush before discrete events are dispatched (#83),      *)
(* except after a default or transition commit on React 19. Continuous     *)
(* events may arrive between a non-sync commit and its passive flush, and  *)
(* no event may arrive between a sync commit and its passive flush.        *)
(*                                                                         *)
(* Mode = "mount":      click, submit and Discrete(Env) wait for passive   *)
(*                      effects after mount.                               *)
(* Mode = "default":    discrete click after a default commit waits on     *)
(*                      React 18 and can run before passive on React 19.   *)
(* Mode = "transition": discrete click after a transition commit waits on  *)
(*                      React 18 and can run before passive on React 19.   *)
(* Mode = "continuous": continuous move can run between a mount/default    *)
(*                      commit and its passive effects.                    *)
(* Mode = "sync":       neither click nor move runs between a sync commit  *)
(*                      and its passive effects.                           *)
(***************************************************************************)
EXTENDS React

CONSTANT Mode

App == Element("App", NoProps)

\* committed is bumped by LayoutEffect; applied is bumped by PassiveEffect.
\* While committed # applied, passive effects for the latest commit are pending.
World == [committed |-> -1, applied |-> -1, sawGap |-> FALSE, sawSyncGap |-> FALSE,
          sawDiscrete |-> FALSE, sawSubmit |-> FALSE, sawMove |-> FALSE,
          submits |-> 0, ext |-> FALSE, moved |-> FALSE, triggered |-> FALSE]

Children == IF Mode = "mount" THEN <<Form("f", <<>>)>> ELSE <<>>

Effects(state) ==
    <<LayoutEffect("l", <<state.n>>), PassiveEffect("p", <<state.n>>)>>

Events(state) ==
    CASE Mode = "mount" -> {"click"}
      [] Mode = "default" -> IF state.n = 0 THEN {} ELSE {"click"}
      [] Mode = "transition" -> IF state.n = 0 THEN {"go"} ELSE {"click"}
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
    CASE action = <<"setup", "l">> ->
           Nothing([w EXCEPT !.committed = ctx.state.n])
      [] action = <<"setup", "p">> ->
           LET w1 == [w EXCEPT !.applied = ctx.state.n]
           IN IF Mode = "default" /\ ctx.state.n = 0 /\ ~w.triggered
              THEN Result([w1 EXCEPT !.triggered = TRUE], <<>>, <<Task("bump", 0)>>)
              ELSE Nothing(w1)
      [] action = <<"task", "bump", 0>> ->
           Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action = <<"event", "go">> ->
           IF Mode = "transition"
           THEN Result(w, <<Transition(Set(ctx.self, "n", 1))>>, <<>>)
           ELSE Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action = <<"event", "click">> ->
           Nothing([CheckGap(w) EXCEPT !.sawDiscrete = TRUE])
      [] action = <<"submit", "f">> ->
           Nothing([CheckGap(w) EXCEPT !.sawSubmit = TRUE, !.submits = @ + 1])
      [] action = <<"event", "move">> ->
           Nothing([CheckGap(w) EXCEPT !.sawMove = TRUE, !.moved = TRUE])
      [] OTHER -> Nothing(w)

Changes(w) ==
    IF Mode = "mount" /\ ~w.ext
    THEN {Discrete(Nothing([CheckGap(w) EXCEPT !.ext = TRUE]))}
    ELSE {}

Small == world.submits <= 1
NoGap == ~world.sawGap
NoSyncGap == ~world.sawSyncGap
=============================================================================

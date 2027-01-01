---------------------------- MODULE WorldReducer ----------------------------
(***************************************************************************)
(* WithWorld(Reduce(...)) and WithWorld(Update(...)) pass the live world   *)
(* to Apply as [arg |-> arg, world |-> world] when React runs the update   *)
(* (#52). Here "mutate" changes world.store in the window between a        *)
(* transition dispatch and its render, so the reducer sees 2.              *)
(***************************************************************************)
EXTENDS React, Naturals

App == Element("App", NoProps)
World == [store |-> 0, dispatched |-> FALSE, mutated |-> FALSE, bonused |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<>>, {"dispatch", "mutate", "bonus"})

Hooks(type, props) == [val |-> 0, bonus |-> 0]

Updaters(fn, old, at) ==
    CASE fn = "read" -> at.world.store
      [] fn = "addStore" -> at.world.store + at.arg
      [] OTHER -> old

Act(type, action, ctx, w) ==
    CASE action = <<"event", "dispatch">> /\ ~w.dispatched ->
           Result([w EXCEPT !.store = 1, !.dispatched = TRUE],
                  <<Transition(WithWorld(Reduce(ctx.self, "val", "read", 0)))>>, <<>>)
      [] action = <<"event", "mutate">> /\ w.dispatched /\ ~w.mutated ->
           Nothing([w EXCEPT !.store = 2, !.mutated = TRUE])
      [] action = <<"event", "bonus">> /\ w.mutated /\ ~w.bonused ->
           Result([w EXCEPT !.bonused = TRUE],
                  <<WithWorld(Update(ctx.self, "bonus", "addStore", 10))>>, <<>>)
      [] OTHER -> Nothing(w)

Done == Quiescent /\ world.bonused /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ReadsRenderWorld ==
    (Quiescent /\ world.bonused) =>
        \A p \in Instances("App") :
            /\ StateOf(p).val \in {1, 2}
            /\ StateOf(p).bonus = 12

NeverExceedsStore ==
    \A p \in Instances("App") : StateOf(p).val <= world.store

\* Expected safety failure in WorldReducerWindow.cfg: proves WithWorld(Reduce)
\* read world.store = 2 when "mutate" ran between "dispatch" and render.
NeverSawMutated ==
    \A p \in Instances("App") : StateOf(p).val # 2
=============================================================================

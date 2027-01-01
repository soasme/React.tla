------------------------- MODULE WorldUpdateEager ---------------------------
(***************************************************************************)
(* On an empty queue, WithWorld(Update(...)) computes eagerState at        *)
(* dispatch and reuses that value at render (hasEagerState), even if world *)
(* changes before the render. A second WithWorld(Update(...)) in the same  *)
(* batch sees a non-empty queue and runs at render with the newer world    *)
(* (#52).                                                                  *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [store |-> 0, step |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF state.eagerVal = 0 THEN {"dispatch", "mutate"} ELSE {})

Hooks(type, props) == [eagerVal |-> 0, queuedVal |-> 0]

Updaters(fn, old, at) == IF fn = "read" THEN at.world.store ELSE old

Act(type, action, ctx, w) ==
    CASE action = <<"event", "dispatch">> /\ w.step = 0 ->
           Result([w EXCEPT !.store = 1, !.step = 1],
                  <<Transition(WithWorld(Update(ctx.self, "eagerVal", "read", 0))),
                    Transition(WithWorld(Update(ctx.self, "queuedVal", "read", 0)))>>,
                  <<>>)
      [] action = <<"event", "mutate">> /\ w.step = 1 ->
           Nothing([w EXCEPT !.store = 2, !.step = 2])
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.step >= 1
    /\ \A p \in Instances("App") : StateOf(p).eagerVal > 0
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

EagerKeepsDispatchValue ==
    (Quiescent /\ world.step >= 1) =>
        \A p \in Instances("App") : StateOf(p).eagerVal = 1

QueuedReadsRenderWorld ==
    (Quiescent /\ world.step = 2) =>
        \A p \in Instances("App") : StateOf(p).queuedVal = 2

\* Expected safety failure in WorldUpdateEagerMutated.cfg: proves "mutate"
\* runs in the window between dispatch and the transition render.
NeverMutated == world.step < 2
=============================================================================

---------------------------- MODULE StoreReducer ----------------------------
(***************************************************************************)
(* A useReducer that reads store.get(atom) when React runs the reducer,    *)
(* modelled with WithWorld(Reduce(...)) (#52):                             *)
(*                                                                         *)
(*   const [shown, rerender] = useReducer(() => store.get(), 0);           *)
(*                                                                         *)
(* When Fixed = FALSE, the listener captures world.store at dispatch time  *)
(* (Set). A silent store write between dispatch and the transition render  *)
(* leaves the screen showing the stale value 1 instead of 2.               *)
(* When Fixed = TRUE, WithWorld(Reduce(...)) reads world.store at render.  *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Display", NoProps)
World == [store |-> 0, started |-> FALSE, updated |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF state.shown = 0 THEN {"start", "silentWrite"} ELSE {})

Hooks(type, props) == [shown |-> 0]

Updaters(fn, old, at) ==
    IF fn = "get" THEN IF "world" \in DOMAIN at THEN at.world.store ELSE 1
    ELSE old

Act(type, action, ctx, w) ==
    CASE action = <<"event", "start">> /\ ~w.started ->
           Result([w EXCEPT !.store = 1, !.started = TRUE],
                  IF Fixed
                  THEN <<Transition(WithWorld(Reduce(ctx.self, "shown", "get", 0)))>>
                  ELSE <<Transition(Set(ctx.self, "shown", 1))>>,
                  <<>>)
      [] action = <<"event", "silentWrite">> /\ w.started /\ ~w.updated ->
           Nothing([w EXCEPT !.store = 2, !.updated = TRUE])
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.started
    /\ \A p \in Instances("Display") : StateOf(p).shown > 0
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ShowsLatest ==
    (Quiescent /\ world.started) =>
        \A p \in Instances("Display") : StateOf(p).shown = world.store
=============================================================================

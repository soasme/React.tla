---------------------------- MODULE JotaiAtomValue ----------------------------
(***************************************************************************)
(* jotai 3.1.1, src/react/useAtomValueRaw.ts, for an atom with a plain     *)
(* (non-promise) value:                                                    *)
(*                                                                         *)
(*   const [[value, , , subscribe], rerender] = useReducer(reducer, ...,   *)
(*       () => createState(store, atom, store.get(atom)));                 *)
(*   useEffect(() => subscribe(rerender), [subscribe]);                    *)
(*                                                                         *)
(*   subscribe = (callback) => {                                           *)
(*     const unsub = store.sub(atom, () => { forceRerender = true; callback(); });*)
(*     needsRerender = forceRerender || !Object.is(value, store.get(atom));*)
(*     if (needsRerender) listener();                                      *)
(*     return unsub; }                                                     *)
(*                                                                         *)
(* The store changes outside React: between the render and the passive     *)
(* effect that subscribes, and later. `value` and `forceRerender` belong   *)
(* to the createState call of the first render.                            *)
(*                                                                         *)
(* Modelled: one atom, one store, one component, the reducer, the          *)
(* subscribe/unsubscribe effect, the forceRerender flag, StrictMode.       *)
(* The reducer reads store.get(atom) when React runs it; Apply cannot read *)
(* the world, so the model sets the value the store had when the listener  *)
(* fired. With one write in flight at a time the two agree.                *)
(* Left out: changing the atom or store prop, promises (see JotaiSuspense),*)
(* derived atoms, onMount.                                                 *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANT Broken   \* TRUE: drop the check after store.sub, to see the invariant fail

App == Element("Price", NoProps)

\* value: the atom in the store. listeners: store.sub callbacks. force: the
\* forceRerender flag of each createState. writes: store writes so far.
World == [value |-> 1, listeners |-> {}, force |-> [i \in {} |-> FALSE], writes |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("subscribe", <<>>)>>, {})

\* createState(store, atom, store.get(atom)): `init` is its captured `value`.
Hooks(type, props) == [seen |-> 1, init |-> 1]

Flag(w, self) == IF self \in DOMAIN w.force THEN w.force[self] ELSE FALSE

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "subscribe">> ->
           LET needs == Flag(w, ctx.self) \/ ctx.state.init # w.value
               w1 == [w EXCEPT !.listeners = @ \cup {ctx.self}]
           IN IF needs /\ ~Broken
              THEN Result([w1 EXCEPT !.force = [i \in DOMAIN @ \cup {ctx.self} |->
                                                  IF i = ctx.self THEN TRUE ELSE @[i]]],
                          <<Set(ctx.self, "seen", w.value)>>, <<>>)
              ELSE Nothing(w1)
      [] action = <<"cleanup", "subscribe">> ->
           Nothing([w EXCEPT !.listeners = @ \ {ctx.self}])

\* store.set(atom, v) from anywhere: a handler, a timer, another component.
Changes(w) ==
    IF w.writes >= 2 THEN {}
    ELSE {LET w1 == [w EXCEPT !.value = v, !.writes = @ + 1]
          IN Result([w1 EXCEPT !.force = [i \in DOMAIN @ \cup w.listeners |->
                                            IF i \in w.listeners THEN TRUE ELSE @[i]]],
                    IF w.listeners = {} THEN <<>>
                    ELSE <<Set(CHOOSE l \in w.listeners : TRUE, "seen", v)>>,
                    <<>>) : v \in {x \in 1..3 : x # w.value}}

\* At rest the screen shows what the store holds.
ShowsStoreValue ==
    Quiescent => \A p \in Instances("Price") : StateOf(p).seen = world.value

\* A subscription for every mounted component and none for an unmounted one.
OneListener ==
    Quiescent => Cardinality(world.listeners) = Cardinality(Instances("Price"))

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world]
=============================================================================

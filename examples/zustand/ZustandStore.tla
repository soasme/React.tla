------------------------- MODULE ZustandStore ---------------------------
(***************************************************************************)
(* zustand v5.1.1: a vanilla store read through useStore. Source:          *)
(* src/vanilla.ts (setState, subscribe) and src/react.ts (useStore).       *)
(*                                                                         *)
(*   const store = createStore(() => ({count: 0}));                        *)
(*   function Counter() {                                                  *)
(*     const count = useStore(store, s => s.count);                        *)
(*     return <button onClick={() => store.setState(s => ({count: s.count + 1}))}>*)
(*   }                                                                     *)
(*                                                                         *)
(* useStore is React.useSyncExternalStore(api.subscribe, useCallback(      *)
(* () => selector(api.getState()), [api, selector]), ...). The store also  *)
(* changes outside React (a socket, a timer: Env), and a click changes it. *)
(*                                                                         *)
(* Left out: listeners that call setState, object-valued selectors (the    *)
(* model has no identity), the server snapshot.                            *)
(***************************************************************************)
EXTENDS React, Naturals

App == Element("Counter", NoProps)
World == [count |-> 0, clicks |-> 0, external |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF w.clicks < 2 THEN {"inc"} ELSE {})

Hooks(type, props) == WithHooks([none |-> 0], <<UseSyncExternalStore("count", <<>>)>>)

Snapshot(name, w, props) == w.count

Act(type, action, ctx, w) ==
    \* store.setState(s => ({count: s.count + 1}))
    CASE action = <<"event", "inc">> ->
           Nothing([w EXCEPT !.count = @ + 1, !.clicks = @ + 1])
      [] OTHER -> Nothing(w)

\* The store changes outside React, up to twice.
Changes(w) ==
    IF w.external = 2 THEN {}
    ELSE {Nothing([w EXCEPT !.count = @ + 1, !.external = @ + 1])}

(* At rest the counter shows the store's count. *)
ShowsStore ==
    Quiescent => \A p \in Instances("Counter") : StateOf(p).count = world.count

Small == Bounded(2, 2)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world]
=========================================================================

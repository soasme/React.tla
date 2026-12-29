------------------------- MODULE ReduxSelector -------------------------
(***************************************************************************)
(* react-redux 9.3.3, src/hooks/useSelector.ts: a selector and an         *)
(* equalityFn that are given to useSelector, and a selector (or the store *)
(* in Provider) that changes between renders.                              *)
(*                                                                         *)
(*   function Panel({ listId }) {                                          *)
(*     const items = useSelector(s => s.lists[listId],                     *)
(*                               (a, b) => a.length === b.length);         *)
(*     return <Show items={items} />;                                      *)
(*   }                                                                     *)
(*                                                                         *)
(* useSelector keeps `cache = { hasValue, value }` in a ref and makes new  *)
(* snapshot functions whenever the selector, the equalityFn or the store's *)
(* getState changes. select(state) runs the selector and then, if the      *)
(* cache has a value, equalityFn(cache.value, selection): if it says equal *)
(* the old value is returned, else the new one; either way the result is   *)
(* stored in the cache. A new snapshot function has no memo, so it uses    *)
(* cache.value, which the old selector (or old store) wrote.               *)
(*                                                                         *)
(* A selection is [src |-> <<store, list>>, n |-> its length]; the         *)
(* equalityFn compares n only. Clicks change listId ("pick") or the store  *)
(* of Provider ("swap"); the store's lists grow from outside (Env).        *)
(*                                                                         *)
(* Modelled: select with cache.value, the built-in useSyncExternalStore    *)
(* reading it. The cache is written when the render commits (Show's layout *)
(* effect); react-redux writes it during the render. A render React drops  *)
(* (a transition that is replaced) would leave a value in the cache there; *)
(* the model cannot show that (React.tla issue #96).                        *)
(* Left out: the dev-mode checks, the server snapshot, Subscription.       *)
(* Eq = "same" (the default, ===) is the control. Keep = TRUE: the fix,    *)
(* which compares only to the last value of the same selector and store.   *)
(***************************************************************************)
EXTENDS React, Naturals

CONSTANTS Eq,    \* "size": compare lengths; "same": ===
          Keep,  \* TRUE: forget cache.value when the selector or store changed
          MaxPicks, MaxGrows

\* lens[k][j]: the length of list j of store k. cache: the last value a Panel committed.
World == [lens |-> [k \in 1..2 |-> [j \in 1..2 |-> 1]], grows |-> 0,
          cache |-> [has |-> 0, val |-> [src |-> <<0, 0>>, n |-> 0], at |-> <<0, 0>>],
          picks |-> 0]

\* s.lists[listId]
Selector(w, k, j) == [src |-> <<k, j>>, n |-> w.lens[k][j]]

EqualFn(a, b) == IF Eq = "size" THEN a.n = b.n ELSE a = b

\* select(state): what getSnapshot returns for the props <<k, j>>.
Select(w, k, j) ==
    LET x == Selector(w, k, j)
        usable == w.cache.has = 1 /\ (~Keep \/ w.cache.at = <<k, j>>)
    IN IF usable /\ EqualFn(w.cache.val, x) THEN w.cache.val ELSE x

Snapshot(name, w, props) == Select(w, props.store, props.list)

App == Element("App", NoProps)

View(type, props, state, w) ==
    IF type = "App" THEN
        Output(<<Element("Panel", [store |-> state.store, list |-> state.list])>>, <<>>,
               {e \in {"pick", "swap"} : w.picks < MaxPicks})
    ELSE IF type = "Panel" THEN
        Output(<<Element("Show", [v |-> state.sel, at |-> <<props.store, props.list>>])>>, <<>>, {})
    ELSE IF type = "Show" THEN
        \* the cache is written when the render commits
        Output(<<>>, <<EveryRender(LayoutEffect("cache", <<>>))>>, {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [store |-> 1, list |-> 1]
    ELSE IF type = "Panel" THEN WithHooks([none |-> 0], <<UseSyncExternalStore("sel", <<"store", "list">>)>>)
    ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "pick">> ->
           Result([w EXCEPT !.picks = @ + 1], <<Set(ctx.self, "list", 3 - ctx.state.list)>>, <<>>)
      [] action = <<"event", "swap">> ->
           Result([w EXCEPT !.picks = @ + 1], <<Set(ctx.self, "store", 3 - ctx.state.store)>>, <<>>)
      [] type = "Show" /\ action = <<"setup", "cache">> ->
           Nothing([w EXCEPT !.cache = [has |-> 1, val |-> ctx.props.v, at |-> ctx.props.at]])
      [] OTHER -> Nothing(w)

\* A list of a store gets longer: dispatch(push(...)) from a socket.
Changes(w) ==
    IF w.grows >= MaxGrows THEN {}
    ELSE {Nothing([w EXCEPT !.lens[k][j] = @ + 1, !.grows = @ + 1]) : k \in 1..2, j \in 1..2}

\* At rest the items shown are those of the list the props select, and as long.
ShowsSelection ==
    Quiescent => \A p \in Instances("Show") :
        /\ PropsOf(p).v.src = PropsOf(p).at
        /\ PropsOf(p).v.n = world.lens[PropsOf(p).at[1]][PropsOf(p).at[2]]

Small == Bounded(2, 1)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     shows |-> {PropsOf(p) : p \in Instances("Show")},
     world |-> world]
====

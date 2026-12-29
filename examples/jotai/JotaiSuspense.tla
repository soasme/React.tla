---------------------------- MODULE JotaiSuspense ----------------------------
(***************************************************************************)
(* jotai 3.1.1, src/react/continuablePromise.ts and useAtomValue.ts.       *)
(*                                                                         *)
(*   const a = atom((get) => get(src) === 1 ? P : Q)    // P, Q: promises  *)
(*   function V({store}) { return <i>{useAtomValue(a, {store})}</i> }      *)
(*   <Suspense fallback="..."><V store={s1}/></Suspense>                   *)
(*   <Suspense fallback="..."><V store={s2}/></Suspense>                   *)
(*                                                                         *)
(* useAtomValue wraps a promise in a "continuable promise" (CP) and throws *)
(* the CP while it is pending. A CP is cached in a module-level WeakMap by *)
(* the promise, and it follows the atom to a newer promise through an      *)
(* abort handler that is registered in the store of whoever made the CP.   *)
(*                                                                         *)
(* Stores 1 and 2 both read the same promise P (1). Store 2's atom then    *)
(* changes to Q (2). Store 2's component is suspended on mount, so it has  *)
(* not subscribed. Q settles. P never does (a request that hangs).        *)
(*                                                                         *)
(* Modelled: the CP map, the abort handlers per store, promises settling,  *)
(* a store's atom changing. Left out: the subscription of a mounted        *)
(* component, rejection, the atom's other dependencies.                    *)
(* Fixed = TRUE: the CP is kept per store, as if the map were keyed by        *)
(* (store, promise) -- the repair this model checks, not jotai's code.     *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANT Fixed

Stores == {1, 2}

App == Element("App", NoProps)

\* val: the promise each store's atom holds (1 = P, 2 = Q).
\* res: settled promises. cp: the CP map, keyed by promise (and by store when
\* Fixed): the promise it currently follows, and whether it is settled.
\* hand: (store, promise) pairs with an abort handler registered.
\* written: stores whose atom was already changed, so the search ends.
\* Store 1 has rendered first, so it made the CP of P.
InitCP == IF Fixed THEN [k \in {<<1, 1>>, <<2, 1>>} |-> [curr |-> 1, done |-> FALSE]]
          ELSE [k \in {<<0, 1>>} |-> [curr |-> 1, done |-> FALSE]]
World == [val |-> <<1, 1>>, res |-> {}, cp |-> InitCP,
          hand |-> IF Fixed THEN {<<1, 1>>, <<2, 1>>} ELSE {<<1, 1>>},
          written |-> {}]

\* WeakMap.get(promise): in jotai the key is the promise; Fixed adds the store.
Key(s, p) == IF Fixed THEN <<s, p>> ELSE <<0, p>>

\* The CP a store's component gets for promise p, made on demand.
CPOf(w, s, p) ==
    IF Key(s, p) \in DOMAIN w.cp THEN w.cp[Key(s, p)]
    ELSE [curr |-> p, done |-> p \in w.res]

View(type, props, state, w) ==
    IF type = "App" THEN
        Output(<<Suspense("a", <<Element("Fallback", [s |-> 1])>>,
                          <<Element("V", [s |-> 1])>>),
                 Suspense("b", <<Element("Fallback", [s |-> 2])>>,
                          <<Element("V", [s |-> 2])>>)>>, <<>>, {})
    ELSE IF type = "Fallback" THEN Output(<<>>, <<>>, {})
    ELSE \* V: const value = useAtomValue(a, {store}); the CP is thrown while pending.
        IF CPOf(w, props.s, w.val[props.s]).done
        THEN Output(<<>>, <<>>, {})
        ELSE Suspend

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) == Nothing(w)

\* A promise settles: every unsettled CP that follows it settles with it.
Settle(w, p) ==
    LET cp2 == [k \in DOMAIN w.cp |->
                  IF w.cp[k].curr = p THEN [w.cp[k] EXCEPT !.done = TRUE]
                  ELSE w.cp[k]]
    IN [w EXCEPT !.res = @ \cup {p}, !.cp = cp2]

\* Store s's atom changes from promise 1 to 2 (src.set). The store aborts the
\* old promise: the handler it holds for it makes the CP follow the new one.
Write(w, s) ==
    LET old == w.val[s]
        k == Key(s, old)
        \* A settled CP stays settled: resolve() a second time does nothing.
        follows == <<s, old>> \in w.hand /\ k \in DOMAIN w.cp /\ ~w.cp[k].done
        moved == IF follows
                 THEN [w.cp EXCEPT ![k] =
                        [curr |-> 2, done |-> 2 \in w.res]]
                 ELSE w.cp
        withQ == IF follows /\ Key(s, 2) \notin DOMAIN moved
                 THEN [k2 \in DOMAIN moved \cup {Key(s, 2)} |->
                         IF k2 = Key(s, 2) THEN moved[k] ELSE moved[k2]]
                 ELSE moved
    IN [w EXCEPT !.val[s] = 2, !.written = @ \cup {s}, !.cp = withQ,
                 !.hand = IF follows THEN @ \cup {<<s, 2>>} ELSE @]

Changes(w) ==
    {Result(Settle(w, p), <<>>, <<>>) : p \in {p \in {1, 2} : p \notin w.res}}
    \cup {Result(Write(w, s), <<>>, <<>>) : s \in {s \in Stores : s \notin w.written}}

\* A store whose current promise has settled shows its component, not a fallback.
\* P (1) may never settle, so a stuck screen here is a real state.
NoStuckFallback ==
    Quiescent =>
      \A s \in Stores :
        (world.val[s] \in world.res) => \E p \in Instances("V") : PropsOf(p).s = s

Small == Bounded(2, 0)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world]
=============================================================================

----------------------------- MODULE StalePromise ------------------------------
(***************************************************************************)
(* A wrapper promise keyed only by the underlying promise (as in jotai's   *)
(* continuablePromise) can leave a Suspense boundary stuck on its fallback *)
(* even after the component's new promise has settled (#53).               *)
(*                                                                         *)
(* Unlike examples/jotai/JotaiSuspense.tla, each suspended render names    *)
(* the wrapper promise with SuspendOn("cp", key), and resolving a promise  *)
(* emits Resolve("cp", k) for each wrapper following it.                   *)
(*                                                                         *)
(* Fixed = FALSE: both stores share wrapper key <<0, 1>>, with only store  *)
(* 1's abort handler. Store 2 moves to Q (2) and Q settles while P (1)     *)
(* hangs, so boundary "b" stays stuck on its fallback -> NoStuckFallback   *)
(* fails.                                                                  *)
(* Fixed = TRUE: each store keeps its own wrapper key <<s, 1>> and abort   *)
(* handler, so Q settling resolves <<2, 1>> and boundary "b" retries.      *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

Stores == {1, 2}

App == Element("App", NoProps)

InitCP == IF Fixed THEN [k \in {<<1, 1>>, <<2, 1>>} |-> [curr |-> 1, done |-> FALSE]]
          ELSE [k \in {<<0, 1>>} |-> [curr |-> 1, done |-> FALSE]]

World == [val |-> <<1, 1>>, res |-> {}, cp |-> InitCP,
          hand |-> IF Fixed THEN {<<1, 1>>, <<2, 1>>} ELSE {<<1, 1>>},
          written |-> {}]

Key(s, p) == IF Fixed THEN <<s, p>> ELSE <<0, p>>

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
    ELSE IF CPOf(w, props.s, w.val[props.s]).done
         THEN Output(<<>>, <<>>, {})
         ELSE SuspendOn("cp", Key(props.s, w.val[props.s]))

Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)

RECURSIVE ResolveKeys(_, _)
ResolveKeys(ks, acc) ==
    IF ks = {} THEN acc
    ELSE LET k == CHOOSE x \in ks : TRUE
         IN ResolveKeys(ks \ {k}, Append(acc, Resolve("cp", k)))

Settle(w, p) ==
    LET hit == {k \in DOMAIN w.cp : w.cp[k].curr = p /\ ~w.cp[k].done}
               \cup {Key(s, p) : s \in {s \in Stores : w.val[s] = p}}
        cp2 == [k \in DOMAIN w.cp |->
                  IF k \in hit THEN [w.cp[k] EXCEPT !.done = TRUE]
                  ELSE w.cp[k]]
    IN Result([w EXCEPT !.res = @ \cup {p}, !.cp = cp2],
              ResolveKeys(hit, <<>>), <<>>)

Write(w, s) ==
    LET old == w.val[s]
        k == Key(s, old)
        follows == <<s, old>> \in w.hand /\ k \in DOMAIN w.cp /\ ~w.cp[k].done
        moved == IF follows
                 THEN [w.cp EXCEPT ![k] =
                        [curr |-> 2, done |-> 2 \in w.res]]
                 ELSE w.cp
        added == follows /\ Key(s, 2) \notin DOMAIN moved
        withQ == IF added
                 THEN [k2 \in DOMAIN moved \cup {Key(s, 2)} |->
                         IF k2 = Key(s, 2) THEN moved[k] ELSE moved[k2]]
                 ELSE moved
        resolved == IF follows /\ 2 \in w.res
                    THEN {k} \cup (IF added THEN {Key(s, 2)} ELSE {})
                    ELSE {}
    IN Result([w EXCEPT !.val[s] = 2, !.written = @ \cup {s}, !.cp = withQ,
                        !.hand = IF follows THEN @ \cup {<<s, 2>>} ELSE @],
              ResolveKeys(resolved, <<>>), <<>>)

Changes(w) ==
    {Settle(w, p) : p \in {p \in {1, 2} : p \notin w.res}}
    \cup {Write(w, s) : s \in {s \in Stores : s \notin w.written}}

\* A store whose current promise has settled shows its component, not a fallback.
NoStuckFallback ==
    Quiescent =>
      \A s \in Stores :
        (world.val[s] \in world.res) => \E p \in Instances("V") : PropsOf(p).s = s

\* Once every promise settles (including the stale one), both stores show V.
RecoversWhenStaleSettles ==
    (Quiescent /\ {1, 2} \subseteq world.res) =>
      \A s \in Stores : \E p \in Instances("V") : PropsOf(p).s = s
=============================================================================

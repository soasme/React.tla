---------------------------- MODULE UseDebounceCallback ----------------------------
(***************************************************************************)
(* useDebounceCallback of usehooks-ts 3.1.1 (src/useDebounceCallback/       *)
(* useDebounceCallback.ts), used in a component that can unmount:           *)
(*                                                                          *)
(*   const debounced = useDebounceCallback(func, 500);   // func is inline  *)
(*   <button onClick={() => debounced(x)}/>                                 *)
(*                                                                          *)
(* The hook, in the order of its lines:                                     *)
(*   useUnmount(() => debouncedFunc.current?.cancel())          // effect 1  *)
(*   const debounced = useMemo(() => debounce(func, ...),                   *)
(*                             [func, delay, options])                      *)
(*   useEffect(() => { debouncedFunc.current = debounce(func, ...) },       *)
(*             [func, delay, options])                          // effect 2  *)
(*   debounced.isPending = () => !!debouncedFunc.current                    *)
(*                                                                          *)
(* A new `func` is a new `useMemo` value, that is a new lodash debounce     *)
(* instance with its own timer. `fn` in the state is the version of `func`; *)
(* the instance's number is that version. A debounce timer is the task      *)
(* "fire" <<instance, call number>>; calling the instance again cancels the *)
(* timer of the earlier call of the same instance only.                     *)
(*                                                                          *)
(* Fixed = TRUE is one instance for the life of the component (the latest   *)
(* func read through a ref), cancelled on unmount, and isPending asking that *)
(* instance. Not modelled: leading, maxWait, flush, lodash's clock.         *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANT Fixed

App == Element("Page", NoProps)

World == [live |-> 0,          \* mounted useUnmount effects: setup - cleanup
          ever |-> FALSE,      \* the useUnmount effect has run once
          calls |-> 0,         \* debounced(...) calls so far
          pend |-> [i \in 1..3 |-> 0],   \* call number of each instance's timer
          fired |-> 0,         \* times func ran
          afterUnmount |-> FALSE,        \* func ran while unmounted
          refSet |-> FALSE]    \* debouncedFunc.current is set

Inst(state) == IF Fixed THEN 1 ELSE state.fn

View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.open THEN Element("Box", NoProps) ELSE Hole>>,
                <<>>, {"close"})
    ELSE Output(<<>>,
                <<PassiveEffect("unmount", <<>>),        \* useUnmount
                  PassiveEffect("ref", <<state.fn>>)>>,  \* the effect that sets the ref
                {"call", "newFn"})

Hooks(type, props) ==
    IF type = "Page" THEN [open |-> TRUE] ELSE [fn |-> 1]

Pending(w) == {Task("fire", <<i, w.pend[i]>>) : i \in {j \in 1..3 : w.pend[j] # 0}}

Act(type, action, ctx, w) ==
    LET i == Inst(ctx.state)
        n == w.calls + 1
        prev == w.pend[i]
        call == [w EXCEPT !.calls = n, !.pend[i] = n]
    IN CASE action = <<"event", "close">> ->
              Result(w, <<Set(ctx.self, "open", FALSE)>>, <<>>)
         [] action = <<"setup", "unmount">> ->
              Nothing([w EXCEPT !.live = @ + 1, !.ever = TRUE])
         [] action = <<"cleanup", "unmount">> ->
              \* The source cancels debouncedFunc.current, an instance nothing calls.
              IF Fixed
              THEN Cancel(Nothing([w EXCEPT !.live = @ - 1,
                                            !.pend = [j \in 1..3 |-> 0]]), Pending(w))
              ELSE Nothing([w EXCEPT !.live = @ - 1])
         [] action = <<"setup", "ref">> ->
              Nothing([w EXCEPT !.refSet = TRUE])
         [] action = <<"cleanup", "ref">> -> Nothing(w)
         [] action = <<"event", "newFn">> ->        \* a render makes a new inline func
              IF ctx.state.fn < 3 /\ ~Fixed
              THEN Result(w, <<Set(ctx.self, "fn", ctx.state.fn + 1)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"event", "call">> ->         \* debounced(x)
              IF w.calls >= 3 THEN Nothing(w)
              ELSE IF prev = 0 THEN Result(call, <<>>, <<Task("fire", <<i, n>>)>>)
              ELSE Cancel(Result(call, <<>>, <<Task("fire", <<i, n>>)>>),
                          {Task("fire", <<i, prev>>)})
         [] action[1] = "task" ->                   \* the timer: func(x) runs
              LET j == action[3][1] IN
              Nothing([w EXCEPT !.pend[j] = 0,
                                !.fired = @ + 1,
                                !.afterUnmount = @ \/ (w.ever /\ w.live = 0)])

\* A debounced function has at most one invocation waiting.
AtMostOneWaiting == Cardinality(DOMAIN tasks) <= 1

\* Once the component is gone, func does not run.
NoCallAfterUnmount == ~world.afterUnmount

\* isPending() says whether the instance the component calls is waiting.
\* The source answers !!debouncedFunc.current, true once the effect has run.
\* Fixed asks the instance itself, so there the invariant is true by construction.
Reported(w, i) == IF Fixed THEN w.pend[i] # 0 ELSE w.refSet
IsPendingIsAccurate ==
    Quiescent =>
        \A p \in Instances("Box") :
            Reported(world, Inst(StateOf(p))) = (world.pend[Inst(StateOf(p))] # 0)

Small == Bounded(2, 3)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world,
     log |-> log]
=============================================================================

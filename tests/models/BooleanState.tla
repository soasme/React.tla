---------------------------- MODULE BooleanState ----------------------------
(***************************************************************************)
(* A boolean update stays queued while React compares the queue with its   *)
(* own updates, whose arg is a number: the one for a store that changed,   *)
(* and the one for a deferred value that lags (issue #42).                 *)
(***************************************************************************)
EXTENDS React

\* TLC compares the fields of two records in the order in which it first read
\* their names, so this puts arg first: before it, fn and hook hide the fault.
Snapshot(arg, w, props) == w.n

App == Element("App", NoProps)
World == [n |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, (IF state.loaded THEN {} ELSE {"load"}) \cup
                   (IF state.text = 0 THEN {"type"} ELSE {}))

Hooks(type, props) ==
    WithHooks([loaded |-> FALSE, ready |-> FALSE, flag |-> FALSE, text |-> 0],
              <<UseSyncExternalStore("n", <<>>), UseDeferredValue("slow", "text")>>)

Act(type, action, ctx, w) ==
    CASE action = <<"event", "load">> ->
           Result(w, <<Set(ctx.self, "loaded", TRUE)>>, <<Task("load", 0)>>)
      \* The store changes while the update to ready is queued.
      [] action = <<"task", "load", 0>> ->
           Result([w EXCEPT !.n = 1], <<Set(ctx.self, "ready", TRUE)>>, <<>>)
      \* The urgent render skips flag, and leaves slow behind text.
      [] action = <<"event", "type">> ->
           Result(w, <<Set(ctx.self, "text", 1),
                       Transition(Set(ctx.self, "flag", TRUE))>>, <<>>)

AllArrives ==
    Quiescent => \A p \in Instances("App") :
        LET s == StateOf(p)
        IN /\ s.n = world.n /\ s.slow = s.text
           /\ s.ready = (world.n = 1)
           /\ s.flag = (s.text = 1)
=============================================================================

----------------------------- MODULE SilentStore -----------------------------
(***************************************************************************)
(* A store that writes its state and tells its subscribers only when it    *)
(* emits (issue #97). With Emits = FALSE a write alone leaves the screen   *)
(* behind the store until something else renders; with Emits = TRUE the    *)
(* same Result emits, as the store does in the fixed code.                 *)
(***************************************************************************)
EXTENDS React

CONSTANT Emits

Snapshot(arg, w, props) == w.n

App == Element("App", NoProps)
World == [n |-> 0]

View(type, props, state, w) == Output(<<>>, <<>>, {"write"})

Hooks(type, props) ==
    WithHooks([none |-> 0], <<Silent(UseSyncExternalStore("n", <<>>))>>)

Act(type, action, ctx, w) ==
    CASE action = <<"event", "write">> ->
           Result([w EXCEPT !.n = 1], IF Emits THEN <<StoreEmit({"n"})>> ELSE <<>>, <<>>)

Shown ==
    Quiescent => \A p \in Instances("App") : StateOf(p).n = world.n
=============================================================================

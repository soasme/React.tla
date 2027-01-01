---------------------------- MODULE SuspendPromise -----------------------------
(***************************************************************************)
(* SuspendOn(name, arg) lets a component name the promise its Suspense     *)
(* boundary waits on, and Resolve(name, arg) marks it settled from Env.    *)
(*                                                                         *)
(* Boundary "a" waits on ("p", 1) and boundary "b" waits on ("p", 2).      *)
(* "b"'s data becomes ready before ("p", 2) resolves, and ("p", 1) settles *)
(* in between. Neither ready data nor retrying "a" may wake "b".           *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [readyA |-> FALSE, settledA |-> FALSE, readyB |-> FALSE, settledB |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("a", <<Element("FA", NoProps)>>, <<Element("A", NoProps)>>),
                    Suspense("b", <<Element("FB", NoProps)>>, <<Element("B", NoProps)>>)>>,
                  <<>>, {})
      [] type = "A" ->
           IF w.readyA THEN Output(<<>>, <<>>, {}) ELSE SuspendOn("p", 1)
      [] type = "B" ->
           IF w.readyB THEN Output(<<>>, <<>>, {}) ELSE SuspendOn("p", 2)
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)

Changes(w) ==
    (IF ~w.readyA
     THEN {Result([w EXCEPT !.readyA = TRUE, !.settledA = TRUE], <<Resolve("p", 1)>>, <<>>)}
     ELSE {})
    \cup
    (IF ~w.readyB
     THEN {Result([w EXCEPT !.readyB = TRUE], <<>>, <<>>)}
     ELSE {})
    \cup
    (IF w.readyB /\ ~w.settledB
     THEN {Result([w EXCEPT !.settledB = TRUE], <<Resolve("p", 2)>>, <<>>)}
     ELSE {})

WaitsForOwnPromise ==
    Quiescent /\ ~world.settledB =>
        Instances("B") = {} /\ Instances("FB") # {}

RetriesWhenSettled ==
    Quiescent =>
        /\ world.settledA => Instances("A") # {}
        /\ (world.settledB /\ world.readyB) => Instances("B") # {}
=============================================================================

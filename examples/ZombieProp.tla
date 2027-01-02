---------------------------- MODULE ZombieProp ------------------------------
(***************************************************************************)
(* A useSyncExternalStore selector reading props.id when a click removes   *)
(* item 1 from the store and transitions id to 2 (#120):                   *)
(*                                                                         *)
(*   function Item({ id }) {                                               *)
(*     const val = useSyncExternalStore(sub, () => store.items[id]);       *)
(*     if (!Fixed && val === 0) throw new Error("zombie");                 *)
(*     return <div />;                                                     *)
(*   }                                                                     *)
(*                                                                         *)
(* The store change renders Item urgently before the transition commits   *)
(* id = 2, and an unguarded selector throws on the stale prop id = 1. React *)
(* renders again with the transition, so Item gets id = 2 and nothing is   *)
(* removed: NoCrash and ShowsCurrent hold, with Fixed = TRUE or not.       *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [has1 |-> TRUE, has2 |-> TRUE, clicked |-> 0]

Snap(name, w, props) ==
    IF props.id = 1 /\ w.has1 THEN 1
    ELSE IF props.id = 2 /\ w.has2 THEN 2
    ELSE 0

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Item", [id |-> state.id])>>, <<>>,
                IF w.clicked = 0 THEN {"next"} ELSE {})
    ELSE IF ~Fixed /\ state.val = 0
    THEN Throw
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [id |-> 1]
    ELSE WithHooks([none |-> 0], <<UseSyncExternalStore("val", <<"id">>)>>)

Act(type, action, ctx, w) ==
    IF action = <<"event", "next">>
    THEN Result([w EXCEPT !.has1 = FALSE, !.clicked = 1],
                <<Transition(Set(ctx.self, "id", 2))>>, <<>>)
    ELSE Nothing(w)

Done == Quiescent /\ world.clicked = 1 /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

NoCrash == status # "unmounted"

ShowsCurrent ==
    (Quiescent /\ world.clicked = 1) =>
        \A p \in Instances("Item") : PropsOf(p).id = 2 /\ StateOf(p).val = 2
=============================================================================

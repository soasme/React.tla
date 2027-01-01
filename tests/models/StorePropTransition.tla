------------------------ MODULE StorePropTransition -------------------------
(***************************************************************************)
(* A UseSyncExternalStore snapshot that reads a prop, with the prop set in *)
(* a transition while the event remains offered in View (#120). Repeated   *)
(* Set updates to the same hook in the same lane overwrite in place so the *)
(* pending queue stays finite instead of growing without bound.            *)
(***************************************************************************)
EXTENDS React, Naturals

App == Element("App", NoProps)
World == [w |-> 1, clicked |-> 0]
Snap(name, w, props) == IF w.w = props.id THEN props.id ELSE 9

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Item", [id |-> state.id])>>, <<>>,
                IF w.clicked = 0 THEN {"go"} ELSE {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [id |-> 1]
    ELSE WithHooks([none |-> 0], <<UseSyncExternalStore("s", <<"id">>)>>)

Act(type, action, ctx, w) ==
    IF action = <<"event", "go">>
    THEN Result([w EXCEPT !.w = 2, !.clicked = 1],
                <<Transition(Set(ctx.self, "id", 2))>>, <<>>)
    ELSE Nothing(w)

Done == Quiescent /\ world.clicked = 1 /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

QueueBounded == \A p \in DOMAIN tree : Len(tree[p].q) <= 1

FinalMatches ==
    (Quiescent /\ world.clicked = 1) =>
        \A p \in Instances("Item") : PropsOf(p).id = 2 /\ StateOf(p).s = 2

\* Expected safety failure in StorePropTransitionTorn.cfg: the urgent store
\* render runs with old prop id = 1 before the transition commits id = 2.
NeverTorn == \A p \in Instances("Item") : StateOf(p).s # 9
=============================================================================

----------------------------- MODULE GroupContext ------------------------------
(***************************************************************************)
(* Modeled on react-transition-group's TransitionGroup + Transition using  *)
(* static contextType = TransitionGroupContext via WithContext (#67).      *)
(*                                                                         *)
(* Group provides [isMounting |-> state.mounting] via Provider("Group").   *)
(* Item reads it through WithContext without changing Item's props.        *)
(* Item "a" mounts with Group (appear = FALSE -> must not enter).          *)
(* Clicking "addB" adds Item "b" (enter = TRUE, appear = FALSE).           *)
(*                                                                         *)
(* Fixed = FALSE: Group never clears mounting in componentDidMount, so "b" *)
(* sees isMounting = TRUE and never enters (AddedItemEnters fails).        *)
(* Fixed = TRUE: Group sets mounting = FALSE in componentDidMount, so "a"  *)
(* gets a context update without prop changes and "b" enters on mount.     *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Group", NoProps)
World == [propsChanged |-> FALSE]

View(type, props, state, w) ==
    IF type = "Group"
    THEN Output(<<Provider("Group", [isMounting |-> state.mounting],
                           <<Memo(KeyedElement("Item", "a", [enter |-> TRUE, appear |-> FALSE]))>>
                           \o (IF state.hasB
                               THEN <<Memo(KeyedElement("Item", "b", [enter |-> TRUE, appear |-> FALSE]))>>
                               ELSE <<>>))>>,
                <<>>,
                IF ~state.hasB THEN {"addB"} ELSE {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "Group"
    THEN ClassState([mounting |-> TRUE, hasB |-> FALSE], {"componentDidMount"})
    ELSE WithContext(ClassState([entered |-> FALSE],
                                {"componentDidMount", "componentDidUpdate"}),
                     "Group", [isMounting |-> FALSE])

Act(type, action, ctx, w) ==
    CASE type = "Group" /\ action = <<"componentDidMount">> ->
           IF Fixed THEN Result(w, <<Set(ctx.self, "mounting", FALSE)>>, <<>>)
           ELSE Nothing(w)
      [] type = "Group" /\ action = <<"event", "addB">> ->
           Result(w, <<Set(ctx.self, "hasB", TRUE)>>, <<>>)
      [] type = "Item" /\ action = <<"componentDidMount">> ->
           LET shouldEnter == IF ctx.context.isMounting
                              THEN ctx.props.appear
                              ELSE ctx.props.enter
           IN IF shouldEnter
              THEN Result(w, <<Set(ctx.self, "entered", TRUE)>>, <<>>)
              ELSE Nothing(w)
      [] type = "Item" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.propsChanged = @ \/ action[2] # ctx.props])
      [] OTHER -> Nothing(w)

AddedItemEnters ==
    (Quiescent /\ \E g \in Instances("Group") : StateOf(g).hasB) =>
        \A p \in {p \in Instances("Item") : tree[p].key = "b"} : StateOf(p).entered

InitialItemDoesNotAppear ==
    \A p \in {p \in Instances("Item") : tree[p].key = "a"} : ~StateOf(p).entered

ContextDidNotChangeProps == ~world.propsChanged
=============================================================================

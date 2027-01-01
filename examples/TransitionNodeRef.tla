------------------------ MODULE TransitionNodeRef -------------------------
(***************************************************************************)
(* Modeled on react-transition-group 4.4.5 <CSSTransition> (#69):          *)
(* - ReactMajor = 18, UseNodeRef = FALSE: uses FindDOMNode(ctx) to locate  *)
(*   the child Host node and apply "f-enter-done".                         *)
(* - ReactMajor = 19, UseNodeRef = TRUE, AttachRef = FALSE: forgot to      *)
(*   attach nodeRef to the child Host, so AppliedToMountedNode fails.      *)
(* - ReactMajor = 19, UseNodeRef = TRUE, AttachRef = TRUE: attaches        *)
(*   nodeRef via RefCallback, recording ctx.dom and passing.               *)
(***************************************************************************)
EXTENDS React

CONSTANTS UseNodeRef, AttachRef

App == Element("Page", NoProps)

World == [appliedTo |-> NoInstance]

View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<Element("Transition", [in |-> state.in])>>, <<>>,
                IF ~state.in THEN {"enter"} ELSE {})
    ELSE Output(<<Host(RefCallback("node", <<>>), <<>>)>>, <<>>, {})

Hooks(type, props) ==
    IF type = "Page" THEN [in |-> FALSE]
    ELSE ClassState([ok |-> TRUE], {"componentDidMount", "componentDidUpdate"})

Act(type, action, ctx, w) ==
    IF type = "Page"
    THEN IF action = <<"event", "enter">> /\ ~ctx.state.in
         THEN Result(w, <<Set(ctx.self, "in", TRUE)>>, <<>>)
         ELSE Nothing(w)
    ELSE CASE action = <<"setup", "node">> ->
                IF AttachRef
                THEN Result(w, <<SetRef(ctx.self, "nodeRef", ctx.dom)>>, <<>>)
                ELSE Nothing(w)
           [] action = <<"cleanup", "node">> ->
                IF AttachRef
                THEN Result(w, <<SetRef(ctx.self, "nodeRef", ctx.dom)>>, <<>>)
                ELSE Nothing(w)
           [] action[1] = "componentDidUpdate" ->
                IF ctx.props.in
                THEN LET target == IF UseNodeRef
                                   THEN ReadRef(ctx, "nodeRef", NoInstance)
                                   ELSE FindDOMNode(ctx)
                     IN Nothing([w EXCEPT !.appliedTo = target])
                ELSE Nothing(w)
           [] OTHER -> Nothing(w)

AppliedToMountedNode ==
    (Quiescent /\ StateOf(RootPath).in) =>
        (world.appliedTo # NoInstance /\ world.appliedTo.path \in DOMAIN tree)
=============================================================================

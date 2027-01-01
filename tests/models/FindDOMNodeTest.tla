-------------------------- MODULE FindDOMNodeTest ---------------------------
(***************************************************************************)
(* ctx.dom, FindDOMNode(ctx) and RemovedIn(major, api, value) (#69).       *)
(*                                                                         *)
(* Box renders a keyed Host directly (with RefCallback("node", <<>>));     *)
(* Wrapper renders Leaf which renders a keyed Host (testing recursive      *)
(* traversal through child components).                                    *)
(* - ReactMajor = 18, UseNodeRef = FALSE: FindDOMNode(ctx) matches         *)
(*   ReadRef(ctx, "nodeRef", NoInstance) on mount, key swap, and hide,     *)
(*   and RemovedIn(19, "legacyAPI", 42) returns 42.                        *)
(* - ReactMajor = 19, UseNodeRef = TRUE: Box reads nodeRef without calling *)
(*   FindDOMNode.                                                          *)
(***************************************************************************)
EXTENDS React

CONSTANT UseNodeRef

App == Element("App", NoProps)

World == [boxDom |-> NoInstance, boxRef |-> NoInstance, wrapDom |-> NoInstance,
          firstBox |-> NoInstance, swapped |-> FALSE, sawEmpty |-> FALSE,
          legacyVal |-> 0, mismatch |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("Box", [show |-> state.show, k |-> state.k]),
                    Element("Wrapper", [k |-> state.k])>>,
                  <<>>,
                  (IF state.k = "a" THEN {"swap"} ELSE {})
                  \cup (IF state.show THEN {"hide"} ELSE {}))
      [] type = "Box" ->
           Output(IF props.show
                  THEN <<KeyedHost(props.k, RefCallback("node", <<>>), <<>>)>>
                  ELSE <<>>,
                  <<>>, {})
      [] type = "Wrapper" ->
           Output(<<Element("Leaf", [k |-> props.k])>>, <<>>, {})
      [] type = "Leaf" ->
           Output(<<KeyedHost(props.k, RefCallback("leaf", <<>>), <<>>)>> , <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [show |-> TRUE, k |-> "a"]
      [] type = "Box" -> ClassState([ok |-> TRUE], {"componentDidMount", "componentDidUpdate"})
      [] type = "Wrapper" -> ClassState([ok |-> TRUE], {"componentDidMount", "componentDidUpdate"})
      [] OTHER -> [none |-> 0]

RecordBox(ctx, w) ==
    LET refNode == ReadRef(ctx, "nodeRef", NoInstance)
        domNode == IF UseNodeRef THEN refNode ELSE FindDOMNode(ctx)
        leg == IF UseNodeRef THEN 42 ELSE RemovedIn(19, "legacyAPI", 42)
    IN [w EXCEPT
          !.boxDom = domNode,
          !.boxRef = refNode,
          !.firstBox = IF w.firstBox = NoInstance THEN domNode ELSE w.firstBox,
          !.swapped = @ \/ (ctx.props.k = "b" /\ ctx.props.show
                            /\ w.firstBox # NoInstance /\ domNode # w.firstBox),
          !.sawEmpty = @ \/ (~ctx.props.show /\ domNode = NoInstance /\ refNode = NoInstance),
          !.legacyVal = leg,
          !.mismatch = @ \/ (domNode # refNode)]

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN CASE action = <<"event", "swap">> /\ ctx.state.k = "a" ->
                Result(w, <<Set(ctx.self, "k", "b")>>, <<>>)
           [] action = <<"event", "hide">> /\ ctx.state.show ->
                Result(w, <<Set(ctx.self, "show", FALSE)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE IF type = "Box"
    THEN CASE action = <<"setup", "node">> ->
                Result(w, <<SetRef(ctx.self, "nodeRef", ctx.dom)>>, <<>>)
           [] action = <<"cleanup", "node">> ->
                Result(w, <<SetRef(ctx.self, "nodeRef", ctx.dom)>>, <<>>)
           [] action = <<"componentDidMount">> ->
                Nothing(RecordBox(ctx, w))
           [] action[1] = "componentDidUpdate" ->
                Nothing(RecordBox(ctx, w))
           [] OTHER -> Nothing(w)
    ELSE IF type = "Wrapper"
    THEN CASE action = <<"componentDidMount">> ->
                Nothing([w EXCEPT !.wrapDom = IF UseNodeRef THEN ctx.dom ELSE FindDOMNode(ctx)])
           [] action[1] = "componentDidUpdate" ->
                Nothing([w EXCEPT !.wrapDom = IF UseNodeRef THEN ctx.dom ELSE FindDOMNode(ctx)])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

DomMatchesRef == ~world.mismatch

WrapperFoundDom ==
    Quiescent => world.wrapDom # NoInstance

LegacyReturnedValue ==
    Quiescent => world.legacyVal = 42
=============================================================================

-------------------------- MODULE FindDOMNodeTest ---------------------------
(***************************************************************************)
(* ctx.dom, FindDOMNode(ctx) and RemovedIn(major, api, value) (#69).       *)
(*                                                                         *)
(* Box renders a keyed Host directly (with RefCallback("node", <<>>));     *)
(* Wrapper renders Leaf which renders a keyed Host (testing recursive      *)
(* traversal through child components). App can swap the Host key, hide    *)
(* the Host, replace Box's key ("k1" -> "k2"), or unmount Box.             *)
(* - ReactMajor = 18, UseNodeRef = FALSE: FindDOMNode(ctx) matches         *)
(*   ReadRef(ctx, "nodeRef", NoInstance) on mount, key swap, hide, key     *)
(*   replacement, and componentWillUnmount, and RemovedIn(19, ..., 42)     *)
(*   returns 42.                                                           *)
(* - ReactMajor = 19, UseNodeRef = TRUE: Box checks ctx.dom against        *)
(*   nodeRef without calling FindDOMNode.                                  *)
(***************************************************************************)
EXTENDS React

CONSTANT UseNodeRef

App == Element("App", NoProps)

World == [boxDom |-> NoInstance, boxRef |-> NoInstance, wrapDom |-> NoInstance,
          firstBox |-> NoInstance, k1UnmountDom |-> NoInstance,
          swapped |-> FALSE, sawEmpty |-> FALSE,
          unmountedWithDom |-> FALSE, replacedKeyWithDom |-> FALSE,
          legacyVal |-> 0, mismatch |-> FALSE, unmountMismatch |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<IF state.showBox
                    THEN KeyedElement("Box", state.boxKey,
                                      [show |-> state.show, k |-> state.k, bk |-> state.boxKey])
                    ELSE Hole,
                    Element("Wrapper", [k |-> state.k])>>,
                  <<>>,
                  (IF state.showBox /\ state.k = "a" THEN {"swap"} ELSE {})
                  \cup (IF state.showBox /\ state.show THEN {"hide"} ELSE {})
                  \cup (IF state.showBox /\ state.boxKey = "k1" THEN {"replaceBox"} ELSE {})
                  \cup (IF state.showBox THEN {"unmountBox"} ELSE {}))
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
    CASE type = "App" -> [showBox |-> TRUE, boxKey |-> "k1", show |-> TRUE, k |-> "a"]
      [] type = "Box" -> ClassState([ok |-> TRUE],
                                    {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
      [] type = "Wrapper" -> ClassState([ok |-> TRUE], {"componentDidMount", "componentDidUpdate"})
      [] OTHER -> [none |-> 0]

DomOf(ctx) == IF UseNodeRef THEN ctx.dom ELSE FindDOMNode(ctx)

RecordBox(ctx, w) ==
    LET refNode == ReadRef(ctx, "nodeRef", NoInstance)
        domNode == DomOf(ctx)
        leg == IF UseNodeRef THEN 42 ELSE RemovedIn(19, "legacyAPI", 42)
    IN [w EXCEPT
          !.boxDom = domNode,
          !.boxRef = refNode,
          !.firstBox = IF w.firstBox = NoInstance THEN domNode ELSE w.firstBox,
          !.swapped = @ \/ (ctx.props.k = "b" /\ ctx.props.show
                            /\ w.firstBox # NoInstance /\ domNode # w.firstBox),
          !.sawEmpty = @ \/ (~ctx.props.show /\ domNode = NoInstance /\ refNode = NoInstance),
          !.replacedKeyWithDom = @ \/ (ctx.props.bk = "k2" /\ ctx.props.show
                                       /\ domNode # NoInstance
                                       /\ w.k1UnmountDom # NoInstance
                                       /\ domNode # w.k1UnmountDom),
          !.legacyVal = leg,
          !.mismatch = @ \/ (domNode # refNode)]

RecordUnmount(ctx, w) ==
    LET refNode == ReadRef(ctx, "nodeRef", NoInstance)
        domNode == DomOf(ctx)
    IN [w EXCEPT
          !.k1UnmountDom = IF ctx.props.bk = "k1" THEN domNode ELSE @,
          !.unmountedWithDom = @ \/ (ctx.props.show /\ domNode # NoInstance /\ domNode = w.boxDom),
          !.unmountMismatch = @ \/ (domNode # refNode) \/ (domNode # w.boxDom)]

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN CASE action = <<"event", "swap">> /\ ctx.state.showBox /\ ctx.state.k = "a" ->
                Result(w, <<Set(ctx.self, "k", "b")>>, <<>>)
           [] action = <<"event", "hide">> /\ ctx.state.showBox /\ ctx.state.show ->
                Result(w, <<Set(ctx.self, "show", FALSE)>>, <<>>)
           [] action = <<"event", "replaceBox">> /\ ctx.state.showBox /\ ctx.state.boxKey = "k1" ->
                Result(w, <<Set(ctx.self, "boxKey", "k2")>>, <<>>)
           [] action = <<"event", "unmountBox">> /\ ctx.state.showBox ->
                Result(w, <<Set(ctx.self, "showBox", FALSE)>>, <<>>)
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
           [] action = <<"componentWillUnmount">> ->
                Nothing(RecordUnmount(ctx, w))
           [] OTHER -> Nothing(w)
    ELSE IF type = "Wrapper"
    THEN CASE action = <<"componentDidMount">> ->
                Nothing([w EXCEPT !.wrapDom = DomOf(ctx)])
           [] action[1] = "componentDidUpdate" ->
                Nothing([w EXCEPT !.wrapDom = DomOf(ctx)])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

DomMatchesRef == ~world.mismatch

UnmountDomMatchesMount == ~world.unmountMismatch

WrapperFoundDom ==
    Quiescent => world.wrapDom # NoInstance

LegacyReturnedValue ==
    Quiescent => world.legacyVal = 42
=============================================================================

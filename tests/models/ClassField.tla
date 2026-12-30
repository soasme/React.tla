----------------------------- MODULE ClassField -----------------------------
(***************************************************************************)
(* The state of a class with a record in it, read with .field in Render, in *)
(* getDerivedStateFromProps and in Do. Manyan 0.38.0 failed on it once     *)
(* state["firstRender"] had read the state first (issue #68).              *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [seen |-> "none"]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Group", [n |-> state.n])>>, <<>>,
                IF state.n = 0 THEN {"next"} ELSE {})
    ELSE IF state["firstRender"] /\ state.children.a = "none"
    THEN Output(<<>>, <<>>, {})
    ELSE Output(<<>>, <<>>, {"mark"})

Hooks(type, props) ==
    IF type = "App" THEN [n |-> 0]
    ELSE ClassState([children |-> [a |-> "none"], firstRender |-> TRUE],
                    {"getDerivedStateFromProps", "componentDidMount",
                     "componentDidUpdate"})

Derived(fn, value, about) ==
    IF fn # "getDerivedStateFromProps" THEN value
    ELSE IF value.firstRender
    THEN [children |-> [a |-> "in"], firstRender |-> FALSE]
    ELSE [value EXCEPT !.children = [a |-> IF about.props.n = 0 THEN "in" ELSE "moved"]]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "next">> -> Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action = <<"event", "mark">> ->
           Result(w, <<Set(ctx.self, "children", [a |-> ctx.state.children.a])>>, <<>>)
      [] action = <<"componentDidMount">> ->
           Nothing([w EXCEPT !.seen = ctx.state.children.a])
      [] action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.seen = ctx.state.children.a])

Follows ==
    Quiescent => \A p \in Instances("Group") : StateOf(p).children.a = world.seen
=============================================================================

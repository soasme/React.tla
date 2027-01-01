------------------------- MODULE React19RemovedApi --------------------------
\* RemovedIn(19, ...) on React 19: the check must fail with a message.
EXTENDS React

App == Element("Legacy", NoProps)
World == [v |-> 0]
View(type, props, state, w) == Output(<<>>, <<LayoutEffect("call", <<>>)>>, {})
Hooks(type, props) == [ok |-> TRUE]
Act(type, action, ctx, w) ==
    IF action = <<"setup", "call">>
    THEN Nothing([w EXCEPT !.v = RemovedIn(19, "ReactDOM.render", 0)])
    ELSE Nothing(w)
=============================================================================

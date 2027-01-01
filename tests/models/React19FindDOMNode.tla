------------------------- MODULE React19FindDOMNode -------------------------
\* ReactDOM.findDOMNode on React 19: the check must fail with a message.
EXTENDS React

App == Element("Legacy", NoProps)
World == [dom |-> NoInstance]
View(type, props, state, w) == Output(<<Host(RefCallback("n", <<>>), <<>>)>>, <<>>, {})
Hooks(type, props) == ClassState([ok |-> TRUE], {"componentDidMount"})
Act(type, action, ctx, w) ==
    IF action = <<"componentDidMount">>
    THEN Nothing([w EXCEPT !.dom = FindDOMNode(ctx)])
    ELSE Nothing(w)
=============================================================================

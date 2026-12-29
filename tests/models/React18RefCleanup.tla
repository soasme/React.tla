---------------------------- MODULE React18RefCleanup ----------------------------
\* A ref callback that returns a cleanup, on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    Output(<<Host(RefCallbackWithCleanup("ref", <<>>), <<>>)>>, <<>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

---------------------------- MODULE React18FormStatus ----------------------------
\* A form action on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<Form("f", <<>>)>>, <<>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

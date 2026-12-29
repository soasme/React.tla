---------------------------- MODULE React18Activity ----------------------------
\* An Activity on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<Activity("hidden", <<>>)>>, <<>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

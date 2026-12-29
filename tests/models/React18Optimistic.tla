---------------------------- MODULE React18Optimistic ----------------------------
\* useOptimistic on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<>>, {})
Hooks(type, props) == WithHooks([n |-> 1], <<UseOptimistic("o", "n")>>)
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

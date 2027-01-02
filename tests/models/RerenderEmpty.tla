--------------------------- MODULE RerenderEmpty ----------------------------
\* Rerender needs at least one update (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Rerender(<<>>)
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

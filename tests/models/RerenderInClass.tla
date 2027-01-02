-------------------------- MODULE RerenderInClass ---------------------------
\* Rerender is for a function component: use getDerivedStateFromProps for a class (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    IF state.n = 0 THEN Rerender(<<Set(Self, "n", 1)>>)
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == ClassState([n |-> 0], {})
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

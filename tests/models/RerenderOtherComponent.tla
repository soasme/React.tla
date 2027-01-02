----------------------- MODULE RerenderOtherComponent -----------------------
\* Cannot update another component while rendering (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    IF state.n = 0 THEN Rerender(<<Set(NoInstance, "n", 1)>>)
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

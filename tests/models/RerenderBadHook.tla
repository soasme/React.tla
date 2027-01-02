-------------------------- MODULE RerenderBadHook ---------------------------
\* Rerender hook must be a state hook of this component (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    IF state.n = 0 THEN Rerender(<<Set(Self, "missing", 1)>>)
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

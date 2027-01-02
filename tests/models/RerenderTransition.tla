------------------------- MODULE RerenderTransition -------------------------
\* Rerender updates cannot be wrapped in Transition (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    IF state.n = 0 THEN Rerender(<<Transition(Set(Self, "n", 1))>>)
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

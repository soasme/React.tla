----------------------- MODULE RerenderNonStateUpdate -----------------------
\* Rerender only accepts Set, Update, or Reduce (#128).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    IF state.n = 0 THEN Rerender(<<SetRef(Self, "r", 1)>>)
    ELSE Output(<<>>, <<>>, {})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

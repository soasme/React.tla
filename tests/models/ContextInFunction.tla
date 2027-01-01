-------------------------- MODULE ContextInFunction ---------------------------
\* WithContext is for a class component, and context is not a field of state (#67).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<>>, {})
Hooks(type, props) == WithContext([n |-> 0], "Theme", "light")
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

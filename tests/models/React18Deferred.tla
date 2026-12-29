---------------------------- MODULE React18Deferred ----------------------------
\* useDeferredValue with an initial value, on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) ==
    Output(<<>>, <<>>, {})
Hooks(type, props) == WithHooks([n |-> 1], <<UseDeferredValueFrom("d", "n", 0)>>)
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

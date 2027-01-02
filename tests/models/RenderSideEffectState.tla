----------------------- MODULE RenderSideEffectState -----------------------
\* State updates belong in Rerender, not in WithSideEffect.
EXTENDS React

App == Element("App", NoProps)
World == 0
View(type, props, state, w) ==
    WithSideEffect(Output(<<>>, <<>>, {}),
                   Result(w, <<Set(Self, "n", 1)>>, <<>>))
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

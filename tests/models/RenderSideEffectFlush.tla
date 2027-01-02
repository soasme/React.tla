----------------------- MODULE RenderSideEffectFlush -----------------------
\* FlushSync is not allowed inside WithSideEffect.
EXTENDS React

App == Element("App", NoProps)
World == 0
View(type, props, state, w) ==
    WithSideEffect(Output(<<>>, <<>>, {}),
                   FlushSync(Nothing(w), "after"))
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) == Nothing(w)
=============================================================================

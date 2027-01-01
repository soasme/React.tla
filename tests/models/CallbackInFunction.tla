------------------------- MODULE CallbackInFunction --------------------------
\* WithCallback is for a class component: useState has no callback (#66).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<PassiveEffect("go", <<>>)>>, {})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) ==
    IF action = <<"setup", "go">>
    THEN Result(w, <<WithCallback(Set(ctx.self, "n", 1), "bad")>>, <<>>)
    ELSE Nothing(w)
=============================================================================

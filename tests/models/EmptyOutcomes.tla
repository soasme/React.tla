--------------------------- MODULE EmptyOutcomes ----------------------------
\* WithOutcomes needs a non-empty set of outcomes (#49).
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) ==
    IF action = <<"setup", "load">>
    THEN Result(w, <<>>, <<WithOutcomes(Task("bad", 0), {})>>)
    ELSE Nothing(w)
=============================================================================

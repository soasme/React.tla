---------------------------- MODULE FlushSyncInEffect ----------------------------
\* flushSync in an effect, where React does not flush: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<LayoutEffect("e", <<>>)>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) ==
    IF action[1] = "setup" THEN FlushSync(Nothing(w), "rest") ELSE Nothing(w)
=============================================================================

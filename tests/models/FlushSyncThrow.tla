---------------------------- MODULE FlushSyncThrow ----------------------------
\* A render that flushSync causes throws and nothing catches it: React 19
\* runs the rest of the handler, React 18 does not (FlushSyncThrow18).
EXTENDS React

App == Element("App", NoProps)
World == [clicked |-> FALSE, rest |-> FALSE]
View(type, props, state, w) ==
    IF state.n > 0 THEN Throw ELSE Output(<<>>, <<>>, {"click"})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) ==
    IF action[1] = "event"
    THEN FlushSync(Result([w EXCEPT !.clicked = TRUE],
                          <<Set(ctx.self, "n", 1)>>, <<>>), "rest")
    ELSE Nothing([w EXCEPT !.rest = TRUE])

RestRunsOn19 ==
    Quiescent /\ world.clicked => (world.rest <=> ReactMajor = 19)
=============================================================================

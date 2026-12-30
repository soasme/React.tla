---------------------------- MODULE FlushSyncUnmounted ----------------------------
\* A task that calls flushSync after an error removed the tree: there is nothing
\* to flush and nothing to throw, so the rest runs on React 18 too.
EXTENDS React

App == Element("App", NoProps)
World == [threw |-> FALSE, late |-> FALSE, rest |-> FALSE]
View(type, props, state, w) ==
    IF state.n > 0 THEN Throw
    ELSE Output(<<>>, <<PassiveEffect("start", <<>>)>>, {"fail"})
Hooks(type, props) == [n |-> 0]
Act(type, action, ctx, w) ==
    CASE action[1] = "setup" -> Result(w, <<>>, <<Task("late", 0)>>)
      [] action[1] = "event" ->
           Result([w EXCEPT !.threw = TRUE], <<Set(ctx.self, "n", 1)>>, <<>>)
      [] action[1] = "task" ->
           FlushSync(Result([w EXCEPT !.late = w.threw],
                            <<Set(ctx.self, "n", 2)>>, <<>>), "rest")
      [] action[1] = "flushed" -> Nothing([w EXCEPT !.rest = TRUE])
      [] OTHER -> Nothing(w)

\* late: the task ran after the click whose render threw. That render is over
\* by then, since no task finishes while it is pending.
RestRuns == Quiescent /\ world.late => world.rest
=============================================================================

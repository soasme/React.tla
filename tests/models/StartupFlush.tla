----------------------------- MODULE StartupFlush ------------------------------
\* A task from before the first render that calls flushSync: the first render
\* does not come between the flush and the rest of the task.
EXTENDS React

App == WithTasks(<<Task("load", 0)>>, Element("App", NoProps))
World == [loaded |-> 0, seen |-> 0]
View(type, props, state, w) == Output(<<>>, <<LayoutEffect("see", <<>>)>>, {})
Hooks(type, props) == [none |-> 0]
Act(type, action, ctx, w) ==
    CASE action[1] = "setup" -> Nothing([w EXCEPT !.seen = w.loaded])
      [] action[1] = "task" -> FlushSync(Nothing([w EXCEPT !.loaded = 1]), "rest")
      [] action[1] = "flushed" -> Nothing([w EXCEPT !.loaded = 2])
      [] OTHER -> Nothing(w)

\* The first commit sees the task not started or done.
NeverHalfLoaded == world.seen # 1
=============================================================================

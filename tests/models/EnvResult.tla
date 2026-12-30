----------------------------- MODULE EnvResult ------------------------------
\* A browser callback that the model runs from Env: it writes a ref of the
\* instance that registered it and starts the work of an await, which a task
\* of the outside finishes by writing the ref again.
EXTENDS React

Nobody == [path |-> <<>>, gen |-> 0]
App == Element("App", NoProps)
World == [me |-> Nobody, calls |-> 0, read |-> {}]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("register", <<>>)>>, {"read"})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "register">> -> Nothing([w EXCEPT !.me = ctx.self])
      [] action = <<"event", "read">> ->
           Nothing([w EXCEPT !.read = @ \cup {ReadRef(ctx, "loads", 0)}])
      \* the task has no component: its name carries the instance
      [] type = "$world" /\ action[1] = "task" ->
           Result(w, <<SetRef(action[3], "loads", 2)>>, <<>>)
      [] OTHER -> Nothing(w)

Deliver(w) ==
    IF w.me = Nobody \/ w.calls > 0 THEN {}
    ELSE {Result([w EXCEPT !.calls = 1], <<SetRef(w.me, "loads", 1)>>,
                 <<Task("done", w.me)>>)}

\* This fails, which shows that the handler reads both what the callback's
\* result wrote and what its task wrote later.
NeverReadsBoth == ~({1, 2} \subseteq world.read)
=============================================================================

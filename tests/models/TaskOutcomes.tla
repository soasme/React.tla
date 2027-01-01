---------------------------- MODULE TaskOutcomes ----------------------------
(***************************************************************************)
(* One task with outcomes finishes with either outcome without doubling    *)
(* the tasks in flight (#49): Settles("fetch", 1) delivers "ok" or "error",*)
(* and WithOutcomes(Task("code", 0), {200, 404}) delivers 200 or 404.      *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})

Hooks(type, props) ==
    [status |-> "pending", data |-> 0, err |-> FALSE, code |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "load">> ->
           Result(w, <<>>, <<Settles("fetch", 1), WithOutcomes(Task("code", 0), {200, 404})>>)
      [] action = <<"task", "fetch", 1, "ok">> ->
           Result(w, <<Set(ctx.self, "status", "ok"),
                       Set(ctx.self, "data", 1),
                       Set(ctx.self, "err", FALSE)>>, <<>>)
      [] action = <<"task", "fetch", 1, "error">> ->
           Result(w, <<Set(ctx.self, "status", "error"),
                       Set(ctx.self, "data", 0),
                       Set(ctx.self, "err", TRUE)>>, <<>>)
      [] action[1] = "task" /\ action[2] = "code" ->
           Result(w, <<Set(ctx.self, "code", action[4])>>, <<>>)

Done == Quiescent /\ tasks = <<>> /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

\* Each outcome-bearing task occupies one entry in tasks, not two.
AtMostTwoTasks == Len(tasks) <= 2

Consistent ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("App") :
            LET s == StateOf(p)
            IN /\ (s.status = "ok" /\ s.data = 1 /\ ~s.err)
                  \/ (s.status = "error" /\ s.data = 0 /\ s.err)
               /\ s.code \in {200, 404}

\* Both fail: the component sees resolve (TaskOutcomesOk.cfg) and reject
\* (TaskOutcomesError.cfg).
NeverResolves == \A p \in Instances("App") : StateOf(p).status # "ok"
NeverRejects == \A p \in Instances("App") : StateOf(p).status # "error"
=============================================================================

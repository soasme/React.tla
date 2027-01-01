-------------------------- MODULE SharedTaskRestart --------------------------
(***************************************************************************)
(* Starting a new Shared task with the same (name, arg) makes Await wait   *)
(* for the new one and replaces the remembered outcome when it settles     *)
(* (#50). Waiter must never observe round 1's outcome before round 2       *)
(* settles, and must match round 2's outcome at rest.                      *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [round |-> 1, latest |-> "none"]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.restarted THEN <<Element("Waiter", NoProps)>> ELSE <<>>,
                  <<PassiveEffect("start", <<>>)>>,
                  IF ~state.restarted THEN {"again"} ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("join", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [restarted |-> FALSE]
      [] OTHER -> [got |-> "none"]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"setup", "start">> ->
           Result(w, <<>>, <<Shared(Settles("fetch", 1))>>)
      [] type = "App" /\ action = <<"event", "again">> ->
           Result([w EXCEPT !.round = 2, !.latest = "none"],
                  <<Set(ctx.self, "restarted", TRUE)>>,
                  <<Shared(Settles("fetch", 1))>>)
      [] type = "Waiter" /\ action = <<"setup", "join">> ->
           Result(w, <<>>, <<Await("fetch", 1)>>)
      [] type = "App" /\ action[1] = "task" ->
           Nothing([w EXCEPT !.latest = action[4]])
      [] type = "Waiter" /\ action[1] = "task" ->
           Result(w, <<Set(ctx.self, "got", action[4])>>, <<>>)
      [] OTHER -> Nothing(w)

Done == Quiescent /\ tasks = <<>> /\ (\A p \in Instances("App") : StateOf(p).restarted) /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

WaitsForRound2 ==
    world.round = 2 =>
        \A p \in Instances("Waiter") :
            /\ (world.latest = "none" => StateOf(p).got = "none")
            /\ (Quiescent /\ tasks = <<>> => StateOf(p).got = world.latest)
=============================================================================

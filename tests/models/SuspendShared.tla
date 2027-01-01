----------------------------- MODULE SuspendShared -----------------------------
(***************************************************************************)
(* SuspendOn works with Shared tasks directly, without Resolve:            *)
(* - Boundary "a" suspends on Shared(Settles("fetch", 1)) inside an error  *)
(*   boundary and renders Fetched on "ok" or throws into Failed on "error".*)
(* - Boundary "b" waterfalls SuspendOn("step", 1) -> SuspendOn("step", 2)  *)
(*   -> Done across two Shared tasks.                                      *)
(***************************************************************************)
EXTENDS React

App ==
    WithTasks(<<Shared(Settles("fetch", 1)), Shared(Task("step", 1))>>,
              Element("Root", NoProps))

World == [fetch |-> "pending", step1 |-> FALSE, step2 |-> FALSE]

View(type, props, state, w) ==
    CASE type = "Root" ->
           Output(<<Suspense("a", <<Element("FA", NoProps)>>, <<Element("EB", NoProps)>>),
                    Suspense("b", <<Element("FB", NoProps)>>, <<Element("Waterfall", NoProps)>>)>>,
                  <<>>, {})
      [] type = "EB" ->
           IF state.failed
           THEN Output(<<Element("Failed", NoProps)>>, <<>>, {})
           ELSE Output(<<Element("Fetch", NoProps)>>, <<>>, {})
      [] type = "Fetch" ->
           CASE w.fetch = "pending" -> SuspendOn("fetch", 1)
             [] w.fetch = "ok" -> Output(<<Element("Fetched", NoProps)>>, <<>>, {})
             [] OTHER -> Throw
      [] type = "Waterfall" ->
           CASE ~w.step1 -> SuspendOn("step", 1)
             [] ~w.step2 -> SuspendOn("step", 2)
             [] OTHER -> Output(<<Element("Done", NoProps)>>, <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "EB" THEN ClassState([failed |-> FALSE], {"getDerivedStateFromError"})
    ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"task", "fetch", 1, "ok">> ->
           Result([w EXCEPT !.fetch = "ok"], <<>>, <<>>)
      [] action = <<"task", "fetch", 1, "error">> ->
           Result([w EXCEPT !.fetch = "error"], <<>>, <<>>)
      [] action = <<"task", "step", 1>> ->
           Result([w EXCEPT !.step1 = TRUE], <<>>, <<Shared(Task("step", 2))>>)
      [] action = <<"task", "step", 2>> ->
           Result([w EXCEPT !.step2 = TRUE], <<>>, <<>>)
      [] OTHER -> Nothing(w)

Updaters(fn, value, arg) ==
    IF fn = "getDerivedStateFromError" THEN [value EXCEPT !.failed = TRUE]
    ELSE value

Step2WaitsForStep2 ==
    Quiescent /\ world.step1 /\ ~world.step2 => Instances("Done") = {}

FinalScreen ==
    (Quiescent /\ tasks = <<>>) =>
        /\ world.fetch = "ok" => Instances("Fetched") # {}
        /\ world.fetch = "error" => Instances("Failed") # {}
        /\ Instances("Done") # {}
=============================================================================

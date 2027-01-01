-------------------------- MODULE SharedTaskCancel --------------------------
(***************************************************************************)
(* Cancelling a Shared task via Cancel or CancelNamed silences only that   *)
(* caller's continuation: the promise stays in flight so other Awaiters    *)
(* (and a StrictMode replay of the same component) still settle with its   *)
(* outcome (#50).                                                          *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [fetchStarted |-> FALSE, namedStarted |-> FALSE, hidden |-> FALSE,
          fetchRuns |-> 0, namedRuns |-> 0, aRanAfterHide |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output((IF state.showA THEN <<KeyedElement("Reader", "a", [role |-> "a"])>> ELSE <<>>)
                  \o <<KeyedElement("Reader", "b", [role |-> "b"])>>,
                  <<>>,
                  IF state.showA THEN {"hide"} ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [showA |-> TRUE]
      [] OTHER -> [got |-> "none", named |-> "none"]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "hide">> ->
           Result([w EXCEPT !.hidden = TRUE], <<Set(ctx.self, "showA", FALSE)>>, <<>>)
      [] type = "Reader" /\ action = <<"setup", "load">> ->
           Result([w EXCEPT !.fetchStarted = TRUE, !.namedStarted = TRUE],
                  <<>>,
                  <<IF ~w.fetchStarted THEN Shared(Settles("fetch", 1))
                    ELSE Await("fetch", 1),
                    IF ~w.namedStarted THEN Shared(Task("named", 1))
                    ELSE Await("named", 1)>>)
      [] type = "Reader" /\ action = <<"cleanup", "load">> ->
           CancelNamed(Cancel(Nothing(w), {Task("fetch", 1)}), {"named"})
      [] action[1] = "task" /\ action[2] = "fetch" ->
           Result([w EXCEPT !.fetchRuns = @ + 1,
                            !.aRanAfterHide = @ \/ (ctx.props.role = "a" /\ w.hidden)],
                  <<Set(ctx.self, "got", action[4])>>, <<>>)
      [] action = <<"task", "named", 1>> ->
           Result([w EXCEPT !.namedRuns = @ + 1,
                            !.aRanAfterHide = @ \/ (ctx.props.role = "a" /\ w.hidden)],
                  <<Set(ctx.self, "named", "done")>>, <<>>)
      [] OTHER -> Nothing(w)

ReaderOf(r) == {p \in Instances("Reader") : PropsOf(p).role = r}

Done == Quiescent /\ tasks = <<>> /\ (\A p \in Instances("App") : ~StateOf(p).showA) /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

CancelledSilent ==
    /\ world.fetchRuns <= 2
    /\ world.namedRuns <= 2
    /\ ~world.aRanAfterHide

AllSettle ==
    (Quiescent /\ tasks = <<>>) =>
        \A b \in ReaderOf("b") :
            /\ StateOf(b).got \in {"ok", "error"}
            /\ StateOf(b).named = "done"
            /\ \A a \in ReaderOf("a") :
                  /\ StateOf(a).got = StateOf(b).got
                  /\ StateOf(a).named = "done"

NeverOk == \A b \in ReaderOf("b") : StateOf(b).got # "ok"
NeverError == \A b \in ReaderOf("b") : StateOf(b).got # "error"
=============================================================================

----------------------------- MODULE SharedTask -----------------------------
(***************************************************************************)
(* A Shared task can be awaited both while pending and after it settles    *)
(* (#50). Reader "a" starts Shared(Settles("fetch", 1)) and                *)
(* Shared(Task("plain", 1)); Reader "b" awaits "fetch" while pending;      *)
(* after clicking "join", Late awaits both already-settled tasks.          *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<KeyedElement("Reader", "a", [role |-> "a"]),
                    KeyedElement("Reader", "b", [role |-> "b"])>>
                  \o IF state.joined THEN <<Element("Late", NoProps)>> ELSE <<>>,
                  <<>>,
                  IF ~state.joined THEN {"join"} ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [joined |-> FALSE]
      [] type = "Reader" -> [got |-> "none"]
      [] OTHER -> [got |-> "none", plain |-> FALSE]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "join">> ->
           Result(w, <<Set(ctx.self, "joined", TRUE)>>, <<>>)
      [] type = "Reader" /\ action = <<"setup", "load">> ->
           IF ctx.props.role = "a"
           THEN Result(w, <<>>, <<Shared(Settles("fetch", 1)), Shared(Task("plain", 1))>>)
           ELSE Result(w, <<>>, <<Await("fetch", 1)>>)
      [] type = "Late" /\ action = <<"setup", "load">> ->
           Result(w, <<>>, <<Await("fetch", 1), Await("plain", 1)>>)
      [] action[1] = "task" /\ action[2] = "fetch" ->
           Result(w, <<Set(ctx.self, "got", action[4])>>, <<>>)
      [] action = <<"task", "plain", 1>> ->
           IF type = "Late" THEN Result(w, <<Set(ctx.self, "plain", TRUE)>>, <<>>)
           ELSE Nothing(w)
      [] OTHER -> Nothing(w)

ReaderOf(r) == {p \in Instances("Reader") : PropsOf(p).role = r}

Done == Quiescent /\ tasks = <<>> /\ (\A p \in Instances("App") : StateOf(p).joined) /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

SameOutcome ==
    (Quiescent /\ tasks = <<>>) =>
        \A a \in ReaderOf("a"), b \in ReaderOf("b") :
            /\ StateOf(a).got \in {"ok", "error"}
            /\ StateOf(b).got = StateOf(a).got
            /\ \A l \in Instances("Late") :
                  /\ StateOf(l).got = StateOf(a).got
                  /\ StateOf(l).plain

\* Because Await runs as a microtask once "fetch" settles, "b" finishes before
\* the next event ("join") can run.
PendingAwaitBeforeJoin ==
    Instances("Late") # {} =>
        \A a \in ReaderOf("a"), b \in ReaderOf("b") :
            StateOf(a).got \in {"ok", "error"} => StateOf(b).got = StateOf(a).got

\* Both fail: a late awaiter receives both "ok" and "error".
NeverLateOk == \A l \in Instances("Late") : StateOf(l).got # "ok"
NeverLateError == \A l \in Instances("Late") : StateOf(l).got # "error"
=============================================================================

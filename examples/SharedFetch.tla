---------------------------- MODULE SharedFetch -----------------------------
(***************************************************************************)
(* SWR-style request deduplication using Shared and Await (#50):           *)
(*                                                                         *)
(*   useEffect(() => {                                                     *)
(*     if (!inFlight) {                                                    *)
(*       inFlight = fetch(1);                                              *)
(*       inFlight.then(ok, err);                                           *)
(*     } else {                                                            *)
(*       inFlight.then(ok, err);                                  // Fixed *)
(*     }                                                                   *)
(*   }, []);                                                               *)
(*                                                                         *)
(* Without the marked line, a second view mounted while the shared promise *)
(* is pending or after it settled stays stuck loading with no result.      *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [started |-> FALSE, outcome |-> "none"]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<KeyedElement("View", "a", NoProps)>>
                  \o IF state.second THEN <<KeyedElement("View", "b", NoProps)>> ELSE <<>>,
                  <<>>,
                  IF ~state.second THEN {"open"} ELSE {})
      [] OTHER -> Output(<<>>, <<PassiveEffect("load", <<>>)>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [second |-> FALSE]
      [] OTHER -> [loading |-> TRUE, data |-> 0, err |-> FALSE]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "open">> ->
           Result(w, <<Set(ctx.self, "second", TRUE)>>, <<>>)
      [] type = "View" /\ action = <<"setup", "load">> ->
           IF ~w.started
           THEN Result([w EXCEPT !.started = TRUE], <<>>, <<Shared(Settles("fetch", 1))>>)
           ELSE IF Fixed THEN Result(w, <<>>, <<Await("fetch", 1)>>)
           ELSE Nothing(w)
      [] type = "View" /\ action = <<"task", "fetch", 1, "ok">> ->
           Result([w EXCEPT !.outcome = "ok"],
                  <<Set(ctx.self, "loading", FALSE),
                    Set(ctx.self, "data", 1),
                    Set(ctx.self, "err", FALSE)>>, <<>>)
      [] type = "View" /\ action = <<"task", "fetch", 1, "error">> ->
           Result([w EXCEPT !.outcome = "error"],
                  <<Set(ctx.self, "loading", FALSE),
                    Set(ctx.self, "data", 0),
                    Set(ctx.self, "err", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

BothMatch ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("View") :
            LET s == StateOf(p)
            IN /\ ~s.loading
               /\ s.err = (world.outcome = "error")
               /\ ~s.err => s.data = 1
=============================================================================

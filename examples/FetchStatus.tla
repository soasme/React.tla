---------------------------- MODULE FetchStatus -----------------------------
(***************************************************************************)
(* A profile view that fetches the current id with Settles (one task that  *)
(* resolves or rejects):                                                   *)
(*                                                                         *)
(*   useEffect(() => {                                                     *)
(*     let ignore = false;                                                 *)
(*     fetch(id).then(                                                     *)
(*       (d) => { if (!ignore) setData(d); },                              *)
(*       () => { if (!ignore) setErr(true); }                              *)
(*     );                                                                  *)
(*     return () => { ignore = true; };                           // Fixed *)
(*   }, [id]);                                                             *)
(*                                                                         *)
(* Without the cleanup, a stale request resolving or rejecting overwrites  *)
(* the screen for the newer id (#49).                                      *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("Profile", NoProps)
World == [last |-> [i \in {1, 2} |-> "none"]]

View(type, props, state, w) ==
    Output(<<>>, <<PassiveEffect("load", <<state.id>>)>>,
           IF state.id < 2 THEN {"next"} ELSE {})

Hooks(type, props) == [id |-> 1, data |-> 0, err |-> FALSE, loading |-> FALSE]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "next">> ->
           Result(w, <<Set(ctx.self, "id", ctx.state.id + 1)>>, <<>>)
      [] action = <<"setup", "load">> ->
           Result(w, <<Set(ctx.self, "loading", TRUE),
                       Set(ctx.self, "err", FALSE)>>,
                  <<Settles("fetch", ctx.state.id)>>)
      [] action = <<"cleanup", "load">> ->
           IF Fixed THEN Cancel(Nothing(w), {Settles("fetch", ctx.state.id)})
           ELSE Nothing(w)
      [] action[1] = "task" /\ action[4] = "ok" ->
           Result([w EXCEPT !.last[action[3]] = "ok"],
                  <<Set(ctx.self, "data", action[3]),
                    Set(ctx.self, "err", FALSE),
                    Set(ctx.self, "loading", FALSE)>>, <<>>)
      [] action[1] = "task" /\ action[4] = "error" ->
           Result([w EXCEPT !.last[action[3]] = "error"],
                  <<Set(ctx.self, "data", 0),
                    Set(ctx.self, "err", TRUE),
                    Set(ctx.self, "loading", FALSE)>>, <<>>)

CurrentOutcome ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Profile") :
            LET s == StateOf(p)
                outcome == world.last[s.id]
            IN /\ ~s.loading
               /\ s.err = (outcome = "error")
               /\ ~s.err => s.data = s.id
=============================================================================

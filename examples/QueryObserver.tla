--------------------------- MODULE QueryObserver ----------------------------
(***************************************************************************)
(* TanStack Query-style per-instance QueryObserver keyed by ctx.self,      *)
(* using UseSelf and PerInstance(UseSyncExternalStore(...)) with no parent *)
(* gen prop (#108).                                                        *)
(*                                                                         *)
(* When Fixed = FALSE, a Query mounted/remounted after the fetch finished  *)
(* registers its observer with stale cur = 0 instead of the query's value. *)
(* When Fixed = TRUE, setup initializes cur from world.query and React's   *)
(* post-subscribe Notify updates the instance to the fresh snapshot.       *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

App == Element("App", NoProps)
World == [query |-> 0, obs |-> EmptyFn, fetched |-> FALSE, remounted |-> FALSE]

Snap(name, w, at) ==
    IF "self" \in DOMAIN at /\ at.self \in DOMAIN w.obs
    THEN w.obs[at.self].cur
    ELSE 0

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.open THEN <<Element("Query", NoProps)>> ELSE <<>>,
                  <<>>,
                  (IF ~w.fetched THEN {"fetch"} ELSE {})
                  \cup (IF state.open /\ state.toggles = 0 THEN {"toggle"}
                        ELSE IF ~state.open THEN {"toggle"}
                        ELSE {}))
      [] type = "Query" ->
           Output(<<Element("Screen",
                            [shown |-> IF state.self \in DOMAIN w.obs
                                       THEN w.obs[state.self].cur ELSE 0])>>,
                  <<StoreSubscription("obs")>>,
                  {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [open |-> TRUE, toggles |-> 0]
      [] type = "Query" ->
           WithHooks([none |-> 0],
                     <<UseSelf("self"), PerInstance(UseSyncExternalStore("obs", <<>>))>>)
      [] OTHER -> [none |-> 0]

UpdateSubscribers(obs, val) ==
    [s \in DOMAIN obs |-> IF obs[s].sub THEN [obs[s] EXCEPT !.cur = val] ELSE obs[s]]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "fetch">> ->
           Nothing([w EXCEPT !.query = 1,
                             !.fetched = TRUE,
                             !.obs = UpdateSubscribers(@, 1)])
      [] type = "App" /\ action = <<"event", "toggle">> ->
           Result([w EXCEPT !.remounted = IF ~ctx.state.open THEN TRUE ELSE @],
                  <<Set(ctx.self, "open", ~ctx.state.open),
                    Set(ctx.self, "toggles", ctx.state.toggles + 1)>>, <<>>)
      [] type = "Query" /\ action = <<"setup", "obs">> ->
           LET cur == IF Fixed THEN w.query ELSE 0
           IN Nothing([w EXCEPT !.obs = Put(@, ctx.self, [sub |-> TRUE, cur |-> cur])])
      [] type = "Query" /\ action = <<"cleanup", "obs">> ->
           IF ctx.self \notin DOMAIN w.obs THEN Nothing(w)
           ELSE Nothing([w EXCEPT !.obs[ctx.self].sub = FALSE])
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.fetched
    /\ world.remounted
    /\ \A p \in Instances("App") : StateOf(p).open
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

ShowsQuery ==
    (Quiescent /\ world.fetched) =>
        \A p \in Instances("Query") :
            StateOf(p).obs = world.query
=============================================================================

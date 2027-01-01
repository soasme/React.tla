--------------------------- MODULE InstanceStore ----------------------------
(***************************************************************************)
(* PerInstance(UseSyncExternalStore(...)) and UseSelf(...) let sibling     *)
(* instances with identical NoProps and remounted instances each keep      *)
(* their own external store entry keyed by ctx.self, with no gen prop      *)
(* (#108).                                                                 *)
(***************************************************************************)
EXTENDS React, FiniteSets

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

App == Element("App", NoProps)
World == [obs |-> EmptyFn, bumps |-> 0, remounted |-> FALSE]

Snap(name, w, at) ==
    IF "self" \in DOMAIN at /\ at.self \in DOMAIN w.obs
    THEN w.obs[at.self].val
    ELSE 0

View(type, props, state, w) ==
    CASE type = "App" ->
           Output((IF state.showA THEN <<KeyedElement("Reader", "a", NoProps)>> ELSE <<>>)
                  \o <<KeyedElement("Reader", "b", NoProps)>>,
                  <<>>,
                  IF state.showA /\ state.toggles = 0 THEN {"hideA"}
                  ELSE IF ~state.showA THEN {"showA"}
                  ELSE {})
      [] type = "Reader" ->
           Output(<<Element("View",
                            [v |-> state.obs,
                             tag |-> IF state.self \in DOMAIN w.obs
                                     THEN w.obs[state.self].tag ELSE 0])>>,
                  <<StoreSubscription("obs")>>,
                  IF state.self.gen = 1 /\ ~state.bumped /\ w.bumps < 1 THEN {"bump"} ELSE {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [showA |-> TRUE, toggles |-> 0]
      [] type = "Reader" ->
           WithHooks([bumped |-> FALSE],
                     <<UseSelf("self"), PerInstance(UseSyncExternalStore("obs", <<>>))>>)
      [] OTHER -> [none |-> 0]

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "hideA">> ->
           Result(w, <<Set(ctx.self, "showA", FALSE), Set(ctx.self, "toggles", 1)>>, <<>>)
      [] type = "App" /\ action = <<"event", "showA">> ->
           Result([w EXCEPT !.remounted = TRUE], <<Set(ctx.self, "showA", TRUE)>>, <<>>)
      [] type = "Reader" /\ action = <<"setup", "obs">> ->
           IF ctx.self \in DOMAIN w.obs THEN Nothing(w)
           ELSE Nothing([w EXCEPT !.obs = Put(@, ctx.self, [val |-> 0, tag |-> 0])])
      [] type = "Reader" /\ action = <<"event", "bump">> ->
           IF w.bumps >= 1 THEN Nothing(w)
           ELSE Result([w EXCEPT !.bumps = @ + 1,
                                 !.obs = Put(@, ctx.self, [val |-> 1, tag |-> 1])],
                       <<Set(ctx.self, "bumped", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

Done ==
    /\ Quiescent
    /\ world.remounted
    /\ \A p \in Instances("App") : StateOf(p).showA
    /\ UNCHANGED vars
Run == Init /\ [][Next \/ Done]_vars

IsolatedSiblings ==
    Quiescent =>
        /\ Cardinality({p \in Instances("Reader") : StateOf(p).obs # 0}) <= world.bumps
        /\ \A p \in Instances("Reader") :
              StateOf(p).obs =
                  (IF StateOf(p).self \in DOMAIN world.obs
                   THEN world.obs[StateOf(p).self].val ELSE 0)

FreshRemount ==
    Quiescent =>
        \A p \in Instances("Reader") :
            StateOf(p).self.gen = 2 => StateOf(p).obs = 0

RenderMatchesStore ==
    Quiescent =>
        \A p \in Instances("Reader") :
            LET v == PropsOf(tree[p].kids[1])
            IN v.v = StateOf(p).obs /\ v.tag = StateOf(p).obs

\* Expected safety failure in InstanceStoreReach.cfg.
NeverBumped == \A p \in Instances("Reader") : StateOf(p).obs = 0
=============================================================================

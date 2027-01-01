---------------------------- MODULE WorldClosure ----------------------------
(***************************************************************************)
(* UseWorld(name) captures a snapshot of world during render into          *)
(* state.name (and ctx.state.name for effects, handlers and tasks) without *)
(* subscribing to world changes (#101).                                    *)
(*                                                                         *)
(* - Env changes world.val from 0 to 1 with no render: Box("B") (memo)     *)
(*   keeps seen = 0 and latest = 0.                                        *)
(* - "abortA" starts a transition render of Box("A") that suspends in      *)
(*   Gate: the dropped render never updates seen or latest.                *)
(* - "bumpA" commits tick = 1 on Box("A"). Child's layout effect runs      *)
(*   before Box("A")'s and sets world.val = 2; Box("A")'s layout effect    *)
(*   still writes render-time ctx.state.seen (<= 1) into ref "latest".     *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)

World == [val |-> 0, bumped |-> FALSE, checkedA |-> FALSE, mismatch |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("s", <<Element("Fallback", NoProps)>>,
                             <<Memo(Element("Box", [id |-> "A", tick |-> state.tickA])),
                               Element("Gate", [hold |-> state.dropA])>>),
                    Memo(Element("Box", [id |-> "B", tick |-> 0]))>>,
                  <<>>,
                  (IF state.tickA = 0 THEN {"bumpA"} ELSE {})
                  \cup (IF ~state.doneDrop /\ state.tickA = 0 THEN {"abortA"} ELSE {}))
      [] type = "Gate" ->
           IF props.hold THEN Suspend ELSE Output(<<>>, <<>>, {})
      [] type = "Fallback" ->
           Output(<<>>, <<>>, {})
      [] type = "Child" ->
           Output(<<>>, <<LayoutEffect("mutate", <<props.tick>>)>>, {})
      [] type = "Box" ->
           WithEvents(
               Output(IF props.id = "A" THEN <<Element("Child", [tick |-> props.tick])>>
                      ELSE <<>>,
                      <<EveryRender(LayoutEffect("sync", <<>>))>>,
                      {}),
               "boxEvents")

Hooks(type, props) ==
    CASE type = "App" -> [tickA |-> 0, dropA |-> FALSE, doneDrop |-> FALSE]
      [] type = "Box" ->
           WithHooks([n |-> 0], <<UseWorld("seen"), UseMemo("doubled", <<"seen">>)>>)
      [] OTHER -> [none |-> 0]

Updaters(fn, a, b) ==
    CASE fn = "seen" -> a.val
      [] fn = "doubled" -> a.seen * 2
      [] fn = "boxEvents" ->
           IF b.props.id = "A" /\ ~a.checkedA THEN {"check"} ELSE {}

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN CASE action = <<"event", "bumpA">> ->
                Result(w, <<Set(ctx.self, "tickA", 1)>>, <<>>)
           [] action = <<"event", "abortA">> ->
                Result(w, <<Transition(Set(ctx.self, "tickA", 1)),
                            Transition(Set(ctx.self, "dropA", TRUE)),
                            Set(ctx.self, "doneDrop", TRUE)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE IF type = "Child"
    THEN CASE action = <<"setup", "mutate">> ->
                IF ctx.props.tick = 1 THEN Nothing([w EXCEPT !.val = 2])
                ELSE Nothing(w)
           [] OTHER -> Nothing(w)
    ELSE IF type = "Box"
    THEN CASE action = <<"setup", "sync">> ->
                Result(w, <<SetRef(ctx.self, "latest", ctx.state.seen)>>, <<>>)
           [] action = <<"event", "check">> ->
                Nothing([w EXCEPT !.checkedA = TRUE,
                                  !.mismatch = @ \/ (ReadRef(ctx, "latest", -1) # ctx.state.seen)])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

Changes(w) ==
    IF w.val = 0 /\ ~w.bumped
    THEN {Nothing([w EXCEPT !.val = 1, !.bumped = TRUE])}
    ELSE {}

NoMismatch == ~world.mismatch

LatestMatchesRender ==
    \A p \in Instances("Box") : RefOf(p, "latest", -1) = StateOf(p).seen

MemoMatchesWorldSnapshot ==
    \A p \in Instances("Box") : StateOf(p).doubled = StateOf(p).seen * 2

BoxBStaysAtMount ==
    \A p \in Instances("Box") :
        PropsOf(p).id = "B" => (StateOf(p).seen = 0 /\ RefOf(p, "latest", -1) = 0)

DroppedRenderNotCommitted ==
    \A p \in Instances("Box") :
        (PropsOf(p).id = "A" /\ PropsOf(p).tick = 0) =>
            (StateOf(p).seen = 0 /\ RefOf(p, "latest", -1) = 0)

ChildMutationDidNotLeakToParent ==
    \A p \in Instances("Box") :
        (PropsOf(p).id = "A" /\ PropsOf(p).tick = 1) =>
            (StateOf(p).seen <= 1 /\ RefOf(p, "latest", -1) = StateOf(p).seen)
=============================================================================

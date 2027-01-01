---------------------------- MODULE WorldEvents ----------------------------
(***************************************************************************)
(* WithEvents(output, fn) offers events computed from the current world    *)
(* and live ctx without waiting for a render (#91).                        *)
(*                                                                         *)
(* Zone sits inside Memo under Suspense. After mount, its passive effect   *)
(* sets the ref "ready" to TRUE, and Env sets world.pending to "enter"     *)
(* with no render of Zone. Zone offers "enter" only while ready, open,     *)
(* visible, and pending = "enter", and clears eventFn when it returns a    *)
(* plain Output after "close".                                             *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)

World == [pending |-> "", sent |-> FALSE, entered |-> FALSE, wasted |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Suspense("s", <<Element("Fallback", NoProps)>>,
                             <<Memo(Element("Zone", [id |-> 1])),
                               Element("Gate", [hold |-> state.hold])>>)>>,
                  <<>>,
                  (IF state.tick < 1 THEN {"bump"} ELSE {})
                  \cup (IF ~state.held THEN {"hold"}
                        ELSE IF state.hold THEN {"release"}
                        ELSE {}))
      [] type = "Gate" ->
           IF props.hold THEN Suspend ELSE Output(<<>>, <<>>, {})
      [] type = "Fallback" ->
           Output(<<>>, <<>>, {})
      [] type = "Zone" ->
           IF state.closed
           THEN Output(<<>>, <<PassiveEffect("attach", <<>>)>>, {})
           ELSE WithEvents(Output(<<>>, <<PassiveEffect("attach", <<>>)>>, {"close"}),
                           "zoneEvents")

Hooks(type, props) ==
    CASE type = "App" -> [tick |-> 0, hold |-> FALSE, held |-> FALSE]
      [] type = "Zone" -> [closed |-> FALSE]
      [] OTHER -> [none |-> 0]

Updaters(fn, w, ctx) ==
    IF fn = "zoneEvents" /\ ReadRef(ctx, "ready", FALSE) /\ w.pending = "enter"
    THEN {"enter"}
    ELSE {}

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN CASE action = <<"event", "bump">> ->
                Result(w, <<Set(ctx.self, "tick", ctx.state.tick + 1)>>, <<>>)
           [] action = <<"event", "hold">> ->
                Result(w, <<Set(ctx.self, "hold", TRUE),
                            Set(ctx.self, "held", TRUE)>>, <<>>)
           [] action = <<"event", "release">> ->
                Result(w, <<Set(ctx.self, "hold", FALSE)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE IF type = "Zone"
    THEN CASE action = <<"setup", "attach">> ->
                Result(w, <<SetRef(ctx.self, "ready", TRUE)>>, <<>>)
           [] action = <<"cleanup", "attach">> ->
                Result(w, <<SetRef(ctx.self, "ready", FALSE)>>, <<>>)
           [] action = <<"event", "enter">> ->
                IF w.pending # "enter" \/ ~ReadRef(ctx, "ready", FALSE) \/ ctx.state.closed
                THEN Nothing([w EXCEPT !.wasted = TRUE])
                ELSE Nothing([w EXCEPT !.pending = "", !.entered = TRUE])
           [] action = <<"event", "close">> ->
                Result(w, <<Set(ctx.self, "closed", TRUE)>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

Changes(w) ==
    IF w.pending = "" /\ ~w.sent
    THEN {Nothing([w EXCEPT !.pending = "enter", !.sent = TRUE])}
    ELSE {}

NoWastedDispatch == ~world.wasted

OffersMatchWorld ==
    \A p \in Instances("Zone") :
        /\ ("enter" \in EventsOf(p))
             <=> (~StateOf(p).closed /\ RefOf(p, "ready", FALSE) /\ world.pending = "enter")
        /\ ("close" \in EventsOf(p)) <=> ~StateOf(p).closed

HiddenOffersNothing ==
    \A p \in DOMAIN tree : tree[p].hidden => EventsOf(p) = {}

EnterWithoutExtraRender ==
    (\A p \in DOMAIN tree : tree[p].type = "Zone" => ~tree[p].state.closed) =>
        Len(SelectSeq(log, LAMBDA e : e.e = "render" /\ e.c = "Zone")) <= 1
=============================================================================

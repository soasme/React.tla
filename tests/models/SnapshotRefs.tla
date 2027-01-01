----------------------------- MODULE SnapshotRefs ------------------------------
(***************************************************************************)
(* WithRefs(UseSyncExternalStore(name, deps)) lets getSnapshot read the    *)
(* instance's refs via ReadRef(arg, refName, initial) and tell a render    *)
(* call (arg.inRender = TRUE) from a later check (arg.inRender = FALSE),   *)
(* matching valtio's useSnapshot (#70).                                    *)
(*                                                                         *)
(* Verified against React 18.3.1 and 19.3.1:                               *)
(* 1. Writing unread property `b` causes 0 re-renders.                     *)
(* 2. A transition render after `b` changed hits the consistency check     *)
(*    (inRender = FALSE), sees mismatch with lastRef, and re-renders.      *)
(* 3. An urgent render after `b` changed commits in a single render.       *)
(* 4. Writing read property `a` re-renders and updates the screen.         *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [a |-> 0, b |-> 0, started |-> FALSE]

RenderCount(c) ==
    Len(SelectSeq(log, LAMBDA e : e.e = "render" /\ e.c = c))

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("C", [n |-> state.n])>>, <<>>,
                IF state.mode = "idle" THEN {"trans", "urgent"} ELSE {})
    ELSE Output(<<>>, <<EveryRender(LayoutEffect("last", <<>>))>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [n |-> 0, mode |-> "idle"]
    ELSE WithHooks([none |-> 0], <<WithRefs(UseSyncExternalStore("snap", <<>>))>>)

Snap(fn, w, arg) ==
    LET fresh == [a |-> w.a, b |-> w.b]
        last == ReadRef(arg, "last", [a |-> -1, b |-> -1])
    IN IF arg.inRender THEN fresh
       ELSE IF last.a = w.a THEN last
       ELSE fresh

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "trans">> ->
           Result([w EXCEPT !.started = TRUE],
                  <<Transition(Set(ctx.self, "n", 1)),
                    Transition(Set(ctx.self, "mode", "trans"))>>, <<>>)
      [] type = "App" /\ action = <<"event", "urgent">> ->
           Result([w EXCEPT !.started = TRUE],
                  <<Set(ctx.self, "n", 1),
                    Set(ctx.self, "mode", "urgent")>>, <<>>)
      [] type = "C" /\ action = <<"setup", "last">> ->
           Result(w, <<SetRef(ctx.self, "last", ctx.state.snap)>>, <<>>)
      [] OTHER -> Nothing(w)

Changes(w) ==
    (IF w.b = 0 /\ ~w.started THEN {Nothing([w EXCEPT !.b = 1])} ELSE {})
    \cup
    (IF w.b = 1 /\ w.started /\ w.a = 0 THEN {Nothing([w EXCEPT !.a = 1])} ELSE {})

CountsMatch ==
    Quiescent =>
        /\ world.a = 0 =>
              \A a \in Instances("App") :
                  CASE StateOf(a).mode = "idle"   -> RenderCount("C") = 1
                    [] StateOf(a).mode = "trans"  ->
                          RenderCount("C") = (IF world.b = 1 THEN 3 ELSE 2)
                    [] StateOf(a).mode = "urgent" -> RenderCount("C") = 2
        /\ world.a = 1 =>
              \A c \in Instances("C") : StateOf(c).snap.a = 1
=============================================================================

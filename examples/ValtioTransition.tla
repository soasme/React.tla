--------------------------- MODULE ValtioTransition ----------------------------
(***************************************************************************)
(* Modeled on valtio 2.3.2 useSnapshot bug 3 (#70):                        *)
(* A component reads only property `a` of an external store. After an      *)
(* unrelated write to `b`, a transition render returns a new snapshot      *)
(* during render (inRender = TRUE), while React's consistency check before *)
(* commit (inRender = FALSE) returns lastSnapshot.current. React discards  *)
(* the transition render and renders the component twice.                  *)
(*                                                                         *)
(* - Fixed = FALSE: render and check disagree -> OneTransitionRender fails.*)
(* - Fixed = TRUE: render applies the same lastSnapshot check -> single    *)
(*   transition render -> OneTransitionRender passes.                      *)
(***************************************************************************)
EXTENDS React

CONSTANT Fixed

App == Element("App", NoProps)
World == [a |-> 0, b |-> 0]

RenderCount(c) ==
    Len(SelectSeq(log, LAMBDA e : e.e = "render" /\ e.c = c))

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("C", [n |-> state.n])>>, <<>>,
                IF state.n = 0 THEN {"go"} ELSE {})
    ELSE Output(<<>>, <<EveryRender(LayoutEffect("last", <<>>))>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [n |-> 0]
    ELSE WithHooks([none |-> 0], <<WithRefs(UseSyncExternalStore("snap", <<>>))>>)

Snap(fn, w, arg) ==
    LET fresh == [a |-> w.a, b |-> w.b]
        last == ReadRef(arg, "last", [a |-> -1, b |-> -1])
    IN IF Fixed \/ ~arg.inRender
       THEN (IF last.a = w.a THEN last ELSE fresh)
       ELSE fresh

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "go">> ->
           Result(w, <<Transition(Set(ctx.self, "n", 1))>>, <<>>)
      [] type = "C" /\ action = <<"setup", "last">> ->
           Result(w, <<SetRef(ctx.self, "last", ctx.state.snap)>>, <<>>)
      [] OTHER -> Nothing(w)

Changes(w) ==
    IF w.b = 0 THEN {Nothing([w EXCEPT !.b = 1])} ELSE {}

OneTransitionRender ==
    RenderCount("C") <= 2
=============================================================================

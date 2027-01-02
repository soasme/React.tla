---------------------------- MODULE PointerFocus ----------------------------
(***************************************************************************)
(* ReactDOM pointer and focus transitions and SetWorld (#131).             *)
(*                                                                         *)
(* RefNode and FltNode attach mouseenter, mouseleave, focus, and blur      *)
(* listeners on "ref" and "flt". RefNode's mouseleave dynamically attaches *)
(* a mousemove listener to verify mousemove runs after mouseleave in the   *)
(* same step. Closing "flt" removes it from world.mounted while keeping    *)
(* its listener attached (detached DOM node), verifying ReactDOM skips     *)
(* leave/blur on unmounted elements.                                       *)
(***************************************************************************)
EXTENDS React, ReactDOM

App == EventsWhenQuiescent(Element("App", NoProps))

World == [dom |-> InitDom, mounted |-> {}, fltReady |-> FALSE,
          n |-> 0, lastKind |-> "", lastFrom |-> NoTarget, lastTo |-> NoTarget,
          stepLog |-> <<>>,
          leaveRel |-> NoTarget, enterRel |-> NoTarget, moveRel |-> NoTarget,
          blurActive |-> NoTarget, blurRel |-> NoTarget,
          focusActive |-> NoTarget, focusRel |-> NoTarget,
          sawRefToFlt |-> FALSE, sawTabToFlt |-> FALSE, unmountedHit |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("RefNode", NoProps),
                    Element("FltNode", [showFlt |-> state.showFlt])>>,
                  <<>>,
                  IF state.showFlt THEN {"closeFlt"} ELSE {})
      [] type = "RefNode" ->
           Output(<<>>, <<LayoutEffect("reg", <<>>)>>, {})
      [] type = "FltNode" ->
           Output(<<>>, <<LayoutEffect("reg", <<>>),
                          LayoutEffect("track", <<props.showFlt>>)>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [showFlt |-> TRUE] ELSE [none |-> 0]

Ev(self, node, names) ==
    [i \in 1..Len(names) |-> ListenOn(self, node, names[i])]

UnEv(self, node, names) ==
    [i \in 1..Len(names) |-> UnlistenOn(self, node, names[i])]

EvNames == <<"mouseenter", "mouseleave", "focus", "blur">>

Act(type, action, ctx, w) ==
    IF type = "App"
    THEN IF action = <<"event", "closeFlt">> /\ ctx.state.showFlt
         THEN Result(w, <<Set(ctx.self, "showFlt", FALSE)>>, <<>>)
         ELSE Nothing(w)
    ELSE IF type = "RefNode"
    THEN CASE action = <<"setup", "reg">> ->
                Result([w EXCEPT !.mounted = @ \cup {"ref"}],
                       Ev(ctx.self, "ref", EvNames), <<>>)
           [] action = <<"cleanup", "reg">> ->
                Result([w EXCEPT !.mounted = @ \ {"ref"}],
                       UnEv(ctx.self, "ref", EvNames), <<>>)
           [] action = <<"event", "mouseleave">> ->
                LET hasMove == ReadRef(ctx, "hasMove", FALSE)
                    w1 == [w EXCEPT !.stepLog = Append(@, "leave:ref"),
                                    !.leaveRel = w.dom.relatedTarget]
                IN IF hasMove THEN Nothing(w1)
                   ELSE Result(w1, <<Listen(ctx.self, "mousemove"),
                                     SetRef(ctx.self, "hasMove", TRUE)>>, <<>>)
           [] action = <<"event", "mousemove">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "move"),
                                  !.moveRel = w.dom.relatedTarget])
           [] action = <<"event", "blur">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "blur:ref"),
                                  !.blurActive = w.dom.activeElement,
                                  !.blurRel = w.dom.relatedTarget])
           [] OTHER -> Nothing(w)
    ELSE IF type = "FltNode"
    THEN CASE action = <<"setup", "reg">> ->
                Result(w, Ev(ctx.self, "flt", EvNames), <<>>)
           [] action = <<"cleanup", "reg">> ->
                Result(w, UnEv(ctx.self, "flt", EvNames), <<>>)
           [] action = <<"setup", "track">> ->
                Nothing(IF ctx.props.showFlt
                        THEN [w EXCEPT !.mounted = @ \cup {"flt"}, !.fltReady = TRUE]
                        ELSE [w EXCEPT !.mounted = @ \ {"flt"}])
           [] action = <<"event", "mouseenter">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "enter:flt"),
                                  !.enterRel = w.dom.relatedTarget])
           [] action = <<"event", "mouseleave">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "leave:flt"),
                                  !.unmountedHit = @ \/ ("flt" \notin w.mounted)])
           [] action = <<"event", "focus">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "focus:flt"),
                                  !.focusActive = w.dom.activeElement,
                                  !.focusRel = w.dom.relatedTarget])
           [] action = <<"event", "blur">> ->
                Nothing([w EXCEPT !.stepLog = Append(@, "blur:flt"),
                                  !.unmountedHit = @ \/ ("flt" \notin w.mounted)])
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

Changes(w) ==
    LET places == IF "flt" \in w.mounted THEN {"ref", "flt"} ELSE {"ref"}
        reset(kind, from, to) ==
            [w EXCEPT !.n = @ + 1, !.lastKind = kind, !.lastFrom = from, !.lastTo = to,
                      !.stepLog = <<>>, !.leaveRel = NoTarget, !.enterRel = NoTarget,
                      !.moveRel = NoTarget, !.blurActive = NoTarget, !.blurRel = NoTarget,
                      !.focusActive = NoTarget, !.focusRel = NoTarget]
    IN IF ~w.fltReady THEN {}
       ELSE DomPrune(w, places, w.mounted)
            \cup (IF w.n >= 2 THEN {}
                  ELSE {PointerMove([reset("pointer", w.dom.pointer, to) EXCEPT
                                       !.sawRefToFlt = @ \/ (w.dom.pointer = "ref" /\ to = "flt")],
                                    to, w.mounted)
                        : to \in places \ {w.dom.pointer}}
                       \cup {FocusMove([reset("focus", w.dom.activeElement, to) EXCEPT
                                          !.sawTabToFlt = @ \/ (w.dom.activeElement = "ref" /\ to = "flt")],
                                       to, w.mounted)
                             : to \in (w.mounted \cup {NoTarget}) \ {w.dom.activeElement}})

PointerOrderCorrect ==
    (world.lastKind = "pointer" /\ world.lastFrom = "ref" /\ world.lastTo = "flt") =>
        /\ world.stepLog = <<"leave:ref", "enter:flt", "move">>
        /\ world.leaveRel = "flt"
        /\ world.enterRel = "ref"
        /\ world.moveRel = NoTarget

BlurBeforeActiveElement ==
    /\ Quiescent => world.dom.relatedTarget = NoTarget
    /\ (world.lastKind = "focus" /\ world.lastFrom = "ref" /\ world.lastTo = "flt") =>
        /\ world.stepLog = <<"blur:ref", "focus:flt">>
        /\ world.blurActive = NoTarget
        /\ world.blurRel = "flt"
        /\ world.focusActive = "flt"
        /\ world.focusRel = "ref"

NoLeaveOnUnmounted == ~world.unmountedHit
=============================================================================

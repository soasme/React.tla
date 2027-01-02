----------------------------- MODULE HoverFocus -----------------------------
(***************************************************************************)
(* Modeled on @floating-ui/react's useFocus (#131), using ReactDOM's       *)
(* FocusMove and FocusTransitions.                                         *)
(*                                                                         *)
(* Focusing "ref" opens Tip (mounting "flt"). Tabbing from "ref" to "flt"  *)
(* runs "ref"'s blur before "flt"'s focus, with activeElement = NoTarget   *)
(* during blur.                                                            *)
(* - Fixed = FALSE: reading world.dom.activeElement synchronously inside   *)
(*   blur sees NoTarget and wrongly closes Tip.                            *)
(* - Fixed = TRUE: deferring the check to Timer("blur", 0, 0) reads        *)
(*   activeElement after focus settles, staying open on "flt" and closing  *)
(*   when blurred away to NoTarget.                                        *)
(***************************************************************************)
EXTENDS React, ReactDOM

CONSTANT Fixed

App == EventsWhenQuiescent(Element("Tip", NoProps))

World == [dom |-> InitDom, mounted |-> {}, n |-> 0, tabbedOut |-> FALSE]

View(type, props, state, w) ==
    CASE type = "Tip" ->
           Output(<<Element("RefNode", NoProps),
                    IF state.open THEN Element("FltNode", NoProps) ELSE Hole>>,
                  <<>>, {})
      [] type = "RefNode" ->
           Output(<<>>, <<LayoutEffect("listen", <<>>)>>, {})
      [] type = "FltNode" ->
           Output(<<>>, <<LayoutEffect("listen", <<>>)>>, {})

Hooks(type, props) ==
    IF type = "Tip" THEN [open |-> FALSE] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    IF type = "RefNode"
    THEN CASE action = <<"setup", "listen">> ->
                Result([w EXCEPT !.mounted = @ \cup {"ref"}],
                       <<ListenOn(ctx.self, "ref", "focus"),
                         ListenOn(ctx.self, "ref", "blur")>>, <<>>)
           [] action = <<"cleanup", "listen">> ->
                Result([w EXCEPT !.mounted = @ \ {"ref"}],
                       <<UnlistenOn(ctx.self, "ref", "focus"),
                         UnlistenOn(ctx.self, "ref", "blur")>>, <<>>)
           [] action = <<"event", "focus">> ->
                Result(w, <<Set(ctx.parent, "open", TRUE)>>, <<>>)
           [] action = <<"event", "blur">> ->
                IF Fixed THEN Result(w, <<>>, <<Timer("blur", 0, 0)>>)
                ELSE IF w.dom.activeElement # "flt"
                THEN Result([w EXCEPT !.tabbedOut = TRUE],
                            <<Set(ctx.parent, "open", FALSE)>>, <<>>)
                ELSE Nothing(w)
           [] action = <<"task", "blur", 0>> ->
                IF w.dom.activeElement # "flt"
                THEN Result([w EXCEPT !.tabbedOut = TRUE],
                            <<Set(ctx.parent, "open", FALSE)>>, <<>>)
                ELSE Nothing(w)
           [] OTHER -> Nothing(w)
    ELSE IF type = "FltNode"
    THEN CASE action = <<"setup", "listen">> ->
                Result([w EXCEPT !.mounted = @ \cup {"flt"}],
                       <<ListenOn(ctx.self, "flt", "focus")>>, <<>>)
           [] action = <<"cleanup", "listen">> ->
                Result([w EXCEPT !.mounted = @ \ {"flt"}],
                       <<UnlistenOn(ctx.self, "flt", "focus")>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE Nothing(w)

Changes(w) ==
    IF w.n >= 2 THEN {}
    ELSE FocusTransitions([w EXCEPT !.n = @ + 1], {"ref", "flt"}, w.mounted)

StaysOpenOnTabToFloating ==
    (Quiescent /\ tasks = <<>> /\ world.dom.activeElement = "flt") =>
        \E p \in Instances("Tip") : StateOf(p).open

ClosesOnBlurAway ==
    (Quiescent /\ tasks = <<>> /\ world.tabbedOut /\ world.dom.activeElement = NoTarget) =>
        \A p \in Instances("Tip") : ~StateOf(p).open
=============================================================================

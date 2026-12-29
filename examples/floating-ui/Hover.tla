------------------------------- MODULE Hover -------------------------------
(***************************************************************************)
(* useHover, useFocus and useDismiss of @floating-ui/react 0.27.20 on the   *)
(* root context of useFloating, with safePolygon as handleClose:            *)
(*                                                                          *)
(*   function Tip() {                                                       *)
(*     const [open, setOpen] = useState(false);                             *)
(*     const {refs, context} = useFloating({open, onOpenChange: setOpen});  *)
(*     const hover = useHover(context, {delay: {open: OD, close: CD},       *)
(*                                      handleClose: safePolygon()});       *)
(*     const focus = useFocus(context);                                     *)
(*     const dismiss = useDismiss(context);                                 *)
(*     const {getReferenceProps, getFloatingProps} =                        *)
(*       useInteractions([hover, focus, dismiss]);                          *)
(*     return <>                                                            *)
(*       <button ref={refs.setReference} {...getReferenceProps()}/>         *)
(*       {open && <div ref={refs.setFloating} {...getFloatingProps()}/>}    *)
(*     </>;                                                                 *)
(*   }                                                                      *)
(*                                                                          *)
(* Source: https://github.com/floating-ui/floating-ui at tag                *)
(* @floating-ui/react@0.27.20 (12d94738472e922e1b3fa31b02b2b61b9ed77e6a),   *)
(* packages/react/src. Line numbers in comments are those of that tag. No   *)
(* code is copied.                                                          *)
(*                                                                          *)
(* The hooks keep their state in refs and in listeners on the DOM; the      *)
(* model keeps those in the world. A native listener is a record in the    *)
(* world that the effect writes in its setup, with the values that its      *)
(* closure captured, and clears in its cleanup. The user (the mouse, the   *)
(* keyboard) and the timers are steps of Env, taken when React is idle.    *)
(*                                                                          *)
(* Delays are booleans: OD and CD are 0 or more than 0 ms. A timer fires   *)
(* at any time. The pointer is over the reference ("ref"), over the        *)
(* floating element ("flt"), in the gap between them ("gap") or away. The *)
(* geometry of safePolygon is its three outcomes for a mousemove: stay    *)
(* (inside the polygon, or on one of the elements), wait (the 40 ms        *)
(* timer) and close, chosen by where the pointer is.                       *)
(*                                                                          *)
(* Fixed = TRUE is the set of changes in docs/bugs-found/floating-ui.md:   *)
(* cleanupMouseMoveHandler also clears safePolygon's timer, the effect of  *)
(* :477-489 runs on unmount only, no handler is bound for a leave while the *)
(* popover is closed, onBlur clears its previous timer, and the timer of   *)
(* the open delay opens the popover only while the pointer is over the      *)
(* reference.                                                              *)
(*                                                                          *)
(* Not modelled: restMs, mouseOnly and touch, blockPointerEvents, the      *)
(* FloatingTree, useClick, the window blur of useFocus, :focus-visible,    *)
(* scroll dismissal, outside press, the position of the floating element.  *)
(***************************************************************************)
EXTENDS React, Naturals, FiniteSets

CONSTANTS
    OD,         \* delay.open > 0
    CD,         \* delay.close > 0
    Safe,       \* handleClose: safePolygon()
    Focus,      \* useFocus is used
    MaxEvents,  \* user steps (pointer, focus, escape, app) the checker may take
    Fixed       \* the changes of docs/bugs-found/floating-ui.md

NoHd == [on |-> FALSE, flt |-> FALSE]
NoMn == [on |-> FALSE, open |-> FALSE, flt |-> FALSE, once |-> FALSE]

App == Element("Page", NoProps)

World ==
    [ \* the instance
      mounted |-> FALSE, inst |-> 1, self |-> [path |-> <<>>, gen |-> 0],
      \* what the last commit showed (useLatestRef, dataRef.floatingContext)
      cop |-> FALSE, cfl |-> FALSE, fc |-> FALSE,
      \* refs of useHover and useFocus
      to |-> 0,                 \* timeoutRef: the id of a timer, 0 for -1
      blk |-> TRUE,             \* blockMouseMoveRef
      hd |-> NoHd,              \* handlerRef and unbindMouseMoveRef: the mousemove listener on the document
      oe |-> "none",            \* dataRef.openEvent: "none", "hover", "focus"
      bf |-> FALSE,             \* blockFocusRef
      bt |-> 0,                 \* the timer of onBlur
      pt |-> 0,                 \* the timer inside safePolygon()
      lnd |-> FALSE,            \* hasLanded inside safePolygon()
      \* listeners that effects have added
      oc |-> FALSE,             \* events.on('openchange') of useHover
      ofc |-> FALSE,            \* ... of useFocus
      hl |-> FALSE,             \* mouseleave of the <html>
      mn |-> NoMn,              \* the listeners on the reference and the floating element
      dm |-> FALSE,             \* keydown of useDismiss
      \* timers: records [id, kind, inst, why]
      tm |-> {}, tn |-> 0,
      \* outside
      pp |-> "away", foc |-> FALSE, n |-> 0,
      \* what the checker looks at
      late |-> 0,               \* calls of onOpenChange after the component unmounted
      spur |-> 0,
      bad |-> 0 ]               \* hover closes it with the pointer on the reference or the floating element              \* onOpenChange(false) while the popover is closed

\* A step of Act: a world, and the updates for React.
Step(w) == [w |-> w, ups |-> <<>>]
Then(s, F(_)) == LET t == F(s.w) IN [w |-> t.w, ups |-> s.ups \o t.ups]
Out(s) == Result(s.w, s.ups, <<>>)

----------------------------------------------------------------------------
\* clearTimeoutIfSet(timeoutRef), utils/clearTimeoutIfSet.ts
ClearTo(w) ==
    IF w.to = 0 THEN Step(w)
    ELSE Step([w EXCEPT !.tm = {t \in @ : t.id # w.to}, !.to = 0])

\* timeoutRef.current = window.setTimeout(...)
StartTo(w, kind, why) ==
    Step([w EXCEPT !.tn = @ + 1, !.to = w.tn + 1,
          !.tm = @ \cup {[id |-> w.tn + 1, kind |-> kind, inst |-> w.inst, why |-> why]}])

\* cleanupMouseMoveHandler(), useHover.ts:221-224
CleanupHandler(w) ==
    IF Fixed THEN Step([w EXCEPT !.hd = NoHd, !.tm = {t \in @ : t.id # w.pt}, !.pt = 0])
    ELSE Step([w EXCEPT !.hd = NoHd])

\* onOpenChange of useFloatingRootContext (useFloatingRootContext.ts:51-57):
\* dataRef.openEvent, the 'openchange' event for the listeners of useHover
\* (:153-169) and useFocus (useFocus.ts:101-114),
\* and the app's callback.
OnOpenChange(w, v, ty, why) ==
    LET w1 == [w EXCEPT !.oe = IF v THEN ty ELSE "none",
                        !.spur = IF ~v /\ ~w.cop THEN @ + 1 ELSE @,
                        !.bad = IF ~v /\ why \in {"hover", "safe-polygon"} /\ w.pp \in {"ref", "flt"} THEN @ + 1 ELSE @]
        s2 == IF w1.oc /\ ~v THEN Then(Step(w1), ClearTo) ELSE Step(w1)
        w3 == IF w1.oc /\ ~v THEN [s2.w EXCEPT !.blk = TRUE] ELSE s2.w
        w4 == IF w3.ofc /\ why = "escape" THEN [w3 EXCEPT !.bf = TRUE] ELSE w3
    IN [w |-> w4, ups |-> <<Set(w.self, "open", v)>>]

\* closeWithDelay(event, runElseBranch, reason), useHover.ts:196-219
CloseWithDelay(w, runElse, why) ==
    IF CD /\ ~w.hd.on
    THEN Then(ClearTo(w), LAMBDA x : StartTo(x, "close", why))
    ELSE IF runElse
         THEN Then(ClearTo(w), LAMBDA x : OnOpenChange(x, FALSE, "none", why))
         ELSE Step(w)

\* The onClose of the HandleClose context, :296-303 and :337-351.
OnClose(w, why) ==
    Then(Then(Step(w), CleanupHandler), LAMBDA x : CloseWithDelay(x, TRUE, why))

\* safePolygon's close() (safePolygon.ts, the inner function): clears its own
\* timer, then onClose().
PolyClose(w, why) ==
    Then(Step([w EXCEPT !.tm = {t \in @ : t.id # w.pt}, !.pt = 0]),
         LAMBDA x : OnClose(x, why))

\* onReferenceMouseEnter (:247-274) with the `open` it captured.
RefEnter(w, capOpen) ==
    LET s == Then(ClearTo(w), LAMBDA x : Step([x EXCEPT !.blk = FALSE]))
    IN IF OD THEN Then(s, LAMBDA x : StartTo(x, "open", "hover"))
       ELSE IF ~capOpen THEN Then(s, LAMBDA x : OnOpenChange(x, TRUE, "hover", "hover"))
       ELSE s

\* timeoutRef.current = window.setTimeout(close, 40) inside safePolygon()
PolyWait(w) ==
    LET id == w.tn + 1
    IN Step([w EXCEPT !.tn = id, !.pt = id,
             !.tm = @ \cup {[id |-> id, kind |-> "poly", inst |-> w.inst, why |-> "safe-polygon"]}])

\* What safePolygon's onMouseMove decides for a pointer at `pos`, given
\* whether the floating element existed when the handler was made.
\* It first clears its timer.
Decide(w, hadFloating, pos) ==
    LET w0 == [w EXCEPT !.tm = {t \in @ : t.id # w.pt}, !.pt = 0,
                        !.lnd = IF pos \in {"ref", "flt"} THEN TRUE ELSE @]
    IN IF ~hadFloating THEN {Step(w0)}                \* !elements.floating: return
       ELSE CASE pos \in {"ref", "flt"} -> {Step(w0)}
              \* inside the polygon: stay; before it has landed on the floating element it
              \* waits 40 ms for the pointer to go on, after it has landed it closes
              [] pos = "gap" -> {Step(w0)} \cup
                                IF w0.lnd THEN {PolyClose(w0, "safe-polygon")} ELSE {PolyWait(w0)}
              [] OTHER -> {PolyClose(w0, "safe-polygon")}

\* onReferenceMouseLeave (:276-331), `open` as captured, and with the pointer at pos.
RefLeave(w, capOpen, pos) ==
    LET w1 == [w EXCEPT !.hd = NoHd]                      \* unbindMouseMoveRef.current()
    IN IF Safe /\ w.fc
       THEN LET s == IF ~capOpen THEN ClearTo(w1) ELSE Step(w1)    \* :289-292
            IN IF Fixed /\ ~capOpen THEN {s}
               ELSE {Then(s, LAMBDA x : Step([x EXCEPT !.hd = [on |-> TRUE, flt |-> x.cfl]]))}     \* :294-326
       ELSE {CloseWithDelay(w1, TRUE, "hover")}

\* onScrollMouseLeave (:333-350): a fresh call of the handler for the mouseleave of
\* `from`, whose target is that element (the pointer is now at `pos`).
ScrollLeave(w, from, pos) ==
    IF ~Safe \/ ~w.fc THEN {Step(w)}
    ELSE LET w0 == [w EXCEPT !.tm = {t \in @ : t.id # w.pt}, !.pt = 0, !.lnd = (from = "flt")]
         IN IF ~w.cfl THEN {Step(w0)}
            ELSE CASE pos \in {"ref", "flt"} -> {Step(w0)}
                   [] pos = "gap" -> {Step(w0)} \cup
                                     IF w0.lnd THEN {PolyClose(w0, "hover")} ELSE {PolyWait(w0)}
                   [] OTHER -> {PolyClose(w0, "hover")}

----------------------------------------------------------------------------
View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.show THEN Element("Tip", NoProps) ELSE Hole>>, <<>>,
                IF w.n >= MaxEvents THEN {} ELSE {"hide", "show"})
    ELSE
      Output(
        <<Host(RefCallback("ref", <<state.rid>>), <<>>),
          IF state.open THEN Host(RefCallback("flt", <<>>), <<>>) ELSE Hole>>,
        <<PassiveEffect("reg", <<>>),
          \* useLatestRef and dataRef.floatingContext: layout effects of every render
          EveryRender(LayoutEffect("ctx", <<>>)),
          \* useHover
          PassiveEffect("oc", <<>>),                                   \* :153-169
          PassiveEffect("hl", <<state.fl, state.open>>),               \* :171-194
          PassiveEffect("main", <<state.rf, state.fl, state.open>>),   \* :244-426
          LayoutEffect("lc", <<state.open>>),                          \* :468-475
          PassiveEffect("un", IF Fixed THEN <<>> ELSE <<state.rf>>),     \* :477-489
          \* useFocus
          PassiveEffect("ofc", <<>>),                                  \* useFocus.ts:101-114
          PassiveEffect("fu", <<>>),                                   \* useFocus.ts:116-120
          \* useDismiss
          PassiveEffect("dm", <<state.open, state.fl>>)>>,             \* useDismiss.ts:368-494
        IF w.n >= MaxEvents THEN {}
        ELSE {"swap"} \cup IF state.open THEN {"appClose"} ELSE {})

Hooks(type, props) ==
    IF type = "Page" THEN [show |-> TRUE]
    ELSE [open |-> FALSE, rid |-> 1, rf |-> 0, fl |-> 0]

Bump(w) == [w EXCEPT !.n = @ + 1]

Act(type, action, ctx, w) ==
  IF action[1] = "event" /\ w.n >= MaxEvents THEN Nothing(w)
  ELSE IF type = "Page" THEN
    CASE action = <<"event", "hide">> ->
           Result([Bump(w) EXCEPT !.pp = "away", !.foc = FALSE], <<Set(ctx.self, "show", FALSE)>>, <<>>)
      [] action = <<"event", "show">> ->
           IF ctx.state.show THEN Nothing(w)
           ELSE \* a new instance: its refs start new
                Result([Bump(w) EXCEPT !.inst = @ + 1, !.cop = FALSE, !.cfl = FALSE, !.fc = FALSE,
                                       !.to = 0, !.blk = TRUE, !.hd = NoHd, !.oe = "none", !.bf = FALSE,
                                       !.bt = 0, !.pt = 0, !.lnd = FALSE],
                       <<Set(ctx.self, "show", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)
  ELSE
    CASE action = <<"setup", "reg">> -> Nothing([w EXCEPT !.mounted = TRUE, !.self = ctx.self])
      [] action = <<"cleanup", "reg">> -> Nothing([w EXCEPT !.mounted = FALSE])
      \* the callback refs: setReference and setFloating set state
      [] action = <<"setup", "ref">> -> Result(w, <<Set(ctx.self, "rf", ctx.state.rid)>>, <<>>)
      [] action = <<"cleanup", "ref">> -> Result(w, <<Set(ctx.self, "rf", 0)>>, <<>>)
      [] action = <<"setup", "flt">> -> Result(w, <<Set(ctx.self, "fl", 1)>>, <<>>)
      [] action = <<"cleanup", "flt">> -> Result(w, <<Set(ctx.self, "fl", 0)>>, <<>>)
      [] action = <<"setup", "ctx">> ->
           Nothing([w EXCEPT !.cop = ctx.state.open, !.cfl = ctx.state.fl > 0, !.fc = TRUE])
      [] action = <<"cleanup", "ctx">> -> Nothing(w)
      [] action = <<"setup", "oc">> -> Nothing([w EXCEPT !.oc = TRUE])
      [] action = <<"cleanup", "oc">> -> Nothing([w EXCEPT !.oc = FALSE])
      [] action = <<"setup", "ofc">> -> Nothing([w EXCEPT !.ofc = Focus])
      [] action = <<"cleanup", "ofc">> -> Nothing([w EXCEPT !.ofc = FALSE])
      \* if (!handleCloseRef.current) return; if (!open) return; (:171-194)
      [] action = <<"setup", "hl">> -> Nothing([w EXCEPT !.hl = Safe /\ ctx.state.open])
      [] action = <<"cleanup", "hl">> -> Nothing([w EXCEPT !.hl = FALSE])
      \* isElement(elements.domReference): the listeners, with the closure of this render
      [] action = <<"setup", "main">> ->
           Nothing([w EXCEPT !.mn = IF ctx.state.rf > 0
                                    THEN [on |-> TRUE, open |-> ctx.state.open, flt |-> ctx.state.fl > 0, once |-> TRUE]
                                    ELSE NoMn])
      [] action = <<"cleanup", "main">> -> Nothing([w EXCEPT !.mn = NoMn])
      \* if (!open) { restTimeoutPendingRef = false; cleanupMouseMoveHandler(); clearPointerEvents() }
      [] action = <<"setup", "lc">> ->
           IF ctx.state.open THEN Nothing(w) ELSE Out(CleanupHandler(w))
      [] action = <<"cleanup", "lc">> -> Nothing(w)
      \* the effect of :477-489: its cleanup runs on unmount and when domReference changes
      [] action = <<"setup", "un">> -> Nothing(w)
      [] action = <<"cleanup", "un">> ->
           LET s == Then(CleanupHandler(w), ClearTo) IN Out(s)
      [] action = <<"setup", "fu">> -> Nothing(w)
      [] action = <<"cleanup", "fu">> ->
           Nothing([w EXCEPT !.tm = {t \in @ : t.id # w.bt}, !.bt = 0])
      [] action = <<"setup", "dm">> -> Nothing([w EXCEPT !.dm = ctx.state.open])
      [] action = <<"cleanup", "dm">> -> Nothing([w EXCEPT !.dm = FALSE])
      \* the app closes it itself: a button inside, a route change
      [] action = <<"event", "appClose">> ->
           Result(Bump(w), <<Set(ctx.self, "open", FALSE)>>, <<>>)
      \* the reference is rendered as another element (a new key): pointer is not on it
      [] action = <<"event", "swap">> ->
           IF w.pp \notin {"away", "gap"} THEN Nothing(w)
           ELSE Result(Bump(w), <<Set(ctx.self, "rid", ctx.state.rid + 1)>>, <<>>)
      [] OTHER -> Nothing(w)

----------------------------------------------------------------------------
\* The outside: the user, and the timers.
Alive(w) == w.mounted /\ w.n < MaxEvents

\* Where the pointer can go. The floating element is there when it was committed.
Places(w) == {"away", "ref"} \cup IF w.cfl THEN {"flt", "gap"} ELSE {}

\* Bind(S, F) runs F on the world of each step of S and joins the updates.
Bind(S, F(_)) == UNION { { [w |-> b.w, ups |-> a.ups \o b.ups] : b \in F(a.w) } : a \in S }

\* All the steps for moving the pointer from `from` to `to`: the mouseleave of
\* what it leaves, then the mouseenter of what it enters.
Pointer(w, from, to, mv) ==
    LET w0 == [Bump(w) EXCEPT !.pp = to]
        m == w.mn
        s0 == {Step(w0)}
        \* the reference: onScrollMouseLeave (added only when open), then onReferenceMouseLeave
        s1 == IF from = "ref" /\ m.on
              THEN Bind(IF m.open THEN Bind(s0, LAMBDA x : ScrollLeave(x, from, to)) ELSE s0,
                        LAMBDA x : RefLeave(x, m.open, to))
              ELSE s0
        \* the floating element: onScrollMouseLeave, then onFloatingMouseLeave
        s2 == IF from = "flt" /\ m.on /\ m.flt
              THEN Bind(Bind(s1, LAMBDA x : ScrollLeave(x, from, to)),
                        LAMBDA x : {CloseWithDelay(x, FALSE, "hover")})
              ELSE s1
        s3 == IF to = "ref" /\ m.on THEN Bind(s2, LAMBDA x : {RefEnter(x, m.open)})
              ELSE IF to = "flt" /\ m.on /\ m.flt THEN Bind(s2, LAMBDA x : {ClearTo(x)})
              ELSE s2
    IN \* the mousemove that comes last, with the handler that mouseleave may have made
       IF mv THEN Bind(s3, LAMBDA x : IF x.hd.on THEN Decide(x, x.hd.flt, x.pp) ELSE {Step(x)})
       ELSE s3

Timers(w) ==
    { LET w1 == [w EXCEPT !.tm = @ \ {t}]
          dead == ~w.mounted \/ t.inst # w.inst
      IN IF dead
         THEN \* a timer of an instance that unmounted: its callback still runs
              Result([w1 EXCEPT !.late = @ + 1], <<>>, <<>>)
         ELSE CASE t.kind = "open" ->           \* :266-270: if (!openRef.current) onOpenChange(true)
                     IF w.cop \/ (Fixed /\ w.pp # "ref") THEN Result(w1, <<>>, <<>>)
                     ELSE Out(OnOpenChange(w1, TRUE, "hover", "hover"))
                [] t.kind = "close" -> Out(OnOpenChange(w1, FALSE, "none", t.why))
                [] t.kind = "poly" -> Out(PolyClose([w1 EXCEPT !.pt = 0], "safe-polygon"))
                [] t.kind = "blur" ->            \* useFocus.ts:159-190
                     IF w.foc THEN Result(w1, <<>>, <<>>)
                     ELSE Out(OnOpenChange(w1, FALSE, "none", "focus"))
    : t \in w.tm }

Outside(w) ==
  IF ~(Quiescent /\ w.mounted) THEN {}
  ELSE
    \* the pointer moves
    { Out(s) : s \in UNION { Pointer(w, w.pp, to, TRUE) : to \in IF w.n < MaxEvents THEN Places(w) \ {w.pp} ELSE {} } }
    \* the first mousemove on the reference after the listeners were added: the `once` listener, :368-372
    \cup { LET m == w.mn
               w1 == [Bump(w) EXCEPT !.mn.once = FALSE]
           IN Out(RefEnter(w1, m.open))
         : x \in IF w.n < MaxEvents /\ w.pp = "ref" /\ w.mn.on /\ w.mn.once THEN {0} ELSE {} }
    \* a mousemove on the document with the handler of safePolygon on it
    \cup { Out(s) : s \in IF w.n < MaxEvents /\ w.hd.on
                          THEN Decide(Bump(w), w.hd.flt, w.pp)
                          ELSE {} }
    \* the pointer leaves the window: mouseleave of what is under it, then the <html> mouseleave, :171-194
    \cup { Out(s) : s \in IF w.n < MaxEvents /\ w.pp # "away"
                          THEN Bind(Pointer(w, w.pp, "away", FALSE),
                                    LAMBDA x : IF w.hl /\ x.oe = "hover"
                                               THEN {OnOpenChange(x, FALSE, "none", "hover")} ELSE {Step(x)})
                          ELSE {} }
    \* the keyboard: focus the reference, leave it, Escape
    \cup { Out(LET w1 == [Bump(w) EXCEPT !.foc = TRUE]
               IN IF w1.bf THEN Step(w1) ELSE OnOpenChange(w1, TRUE, "focus", "focus")) :
           x \in IF Focus /\ w.n < MaxEvents /\ ~w.foc /\ w.mn.on THEN {0} ELSE {} }
    \cup { Out(LET w0 == IF Fixed THEN [Bump(w) EXCEPT !.tm = {t \in @ : t.id # w.bt}] ELSE Bump(w)
                   w1 == [w0 EXCEPT !.foc = FALSE, !.bf = FALSE, !.tn = @ + 1, !.bt = w.tn + 1,
                          !.tm = @ \cup {[id |-> w.tn + 1, kind |-> "blur", inst |-> w.inst, why |-> "focus"]}]
               IN Step(w1)) :
           x \in IF Focus /\ w.n < MaxEvents /\ w.foc THEN {0} ELSE {} }
    \cup { Out(OnOpenChange(Bump(w), FALSE, "none", "escape")) :
           x \in IF w.n < MaxEvents /\ w.dm THEN {0} ELSE {} }
    \* a floating element that was unmounted is no longer under the pointer
    \cup { Result([w EXCEPT !.pp = "away"], <<>>, <<>>) :
           x \in IF w.pp \in {"flt", "gap"} /\ ~w.cfl THEN {0} ELSE {} }

Outer(w) == Outside(w) \cup IF Quiescent THEN Timers(w) ELSE {}

----------------------------------------------------------------------------
\* What must hold.

TipOpen == \E p \in Instances("Tip") : StateOf(p).open
LiveTimers == {t \in world.tm : t.inst = world.inst}

\* A popover that the pointer opened is closed once the pointer is away, unless
\* something is left that will close it: a timer, or the handler of safePolygon.
NoStuckOpen ==
    (Quiescent /\ world.mounted /\ world.n < MaxEvents) =>
        ~(TipOpen /\ world.oe = "hover" /\ world.pp = "away" /\ ~world.foc
          /\ ~world.hd.on /\ LiveTimers = {} /\ world.cop)

\* A closed popover has no listener of safePolygon on the document.
NoHandlerWhenClosed ==
    (Quiescent /\ world.mounted) => (~TipOpen => ~world.hd.on)

\* Once the component unmounted, the hooks do not call onOpenChange.
NoCallbackAfterUnmount == world.late = 0

\* onOpenChange(false) is for a popover that is open.
CloseMeansOpen == world.spur = 0

\* Hover does not close the popover while the pointer is on it.
NoCloseUnderPointer == (Safe \/ CD) => world.bad = 0

\* A closed popover has no timer of safePolygon left.
NoPolygonTimerWhenClosed ==
    (Quiescent /\ world.mounted /\ world.n < MaxEvents) =>
        (~TipOpen => \A t \in LiveTimers : t.kind # "poly")

Small == Bounded(2, 0) /\ world.n <= MaxEvents

Brief ==
    [tip |-> {<<StateOf(p).open, StateOf(p).rf, StateOf(p).fl>> : p \in Instances("Tip")},
     pp |-> world.pp, oe |-> world.oe, hd |-> world.hd.on, hdf |-> world.hd.flt,
     mn |-> <<world.mn.on, world.mn.open, world.mn.flt, world.mn.once>>,
     tm |-> {<<t.kind, t.inst>> : t \in world.tm}, to |-> world.to, foc |-> world.foc, cop |-> world.cop,
     late |-> world.late, spur |-> world.spur, bad |-> world.bad, n |-> world.n, inst |-> world.inst]
=============================================================================

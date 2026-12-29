------------------------------ MODULE RadixToast ------------------------------
(***************************************************************************)
(* @radix-ui/react-toast 1.3.8 (packages/react/toast/src/toast.tsx at the   *)
(* release commit ae67d893): <Toast.Provider>, <Toast.Viewport>, <Toast.Root>*)
(* (Toast) and its ToastImpl. Source lines are of that file.                *)
(*                                                                          *)
(* App is the page and the Provider: its state is the Provider's `viewport`  *)
(* (0 or the id of the Viewport node), `toastCount`, and what the page      *)
(* renders (is the Viewport there, which key, is the Toast there, its       *)
(* `duration` and, when Controlled, its `open`). isClosePausedRef is        *)
(* world.paused. Children, in the order of the page: Viewport, Toast.       *)
(*                                                                          *)
(*  Viewport  [id, has]    the ref callback (:215, setViewport at :139) and the     *)
(*                         effect with the native listeners (:249-:300).    *)
(*  Toast     [ctl, open, dur, vp]  useControllableState and Presence.      *)
(*                         ForceMount keeps ToastImpl while closed.         *)
(*  Impl      [open, dur, vp]  the timer (:553-:632): listen (:584),        *)
(*                         open (:606), clear (:623), count (:629).         *)
(*                         Its refs: start, rem (closeTimerStartTimeRef,    *)
(*                         closeTimerRemainingTimeRef). closeTimerRef is    *)
(*                         world.timer.                                     *)
(*                                                                          *)
(* Time. world.now is Date.now(), a number of ticks that starts at T0, far  *)
(* from the 0 of closeTimerStartTimeRef's initial value. The timer is in    *)
(* the world: setTimeout(handleClose, d) is `on` at now + d, and Impl has   *)
(* the event "fire" when it is due. A tick never passes a due timer.        *)
(* "Infinity" is the number 99, which startTimer ignores.                   *)
(*                                                                          *)
(* The user is in the world: ptr (pointer over the viewport wrapper), foc   *)
(* (focus inside it), win (the window has focus). The native listeners of   *)
(* the Viewport run only while its effect has attached them (vpL). A        *)
(* CustomEvent dispatched on the viewport reaches the listeners ToastImpl   *)
(* attached to the same node (tL): the model sets world.sig, and ToastImpl  *)
(* handles it in its event "pause" or "resume", with its own refs. Nothing  *)
(* else happens in between.                                                 *)
(*                                                                          *)
(* Not in the file: world.disp and world.opn, what is on the screen (a      *)
(* layout effect of Impl), and world.acc, the ticks a toast was open, on    *)
(* the screen and not held: what the toast has had of its duration.         *)
(*                                                                          *)
(* Fix is a set of the changes of docs/bugs-found/radix-toast.md, by the   *)
(* name of the bug they fix: "zero" (startTimer(0)), "held" (resume only    *)
(* when nothing holds the toast), "mount" (read the pointer, focus and      *)
(* window when a toast appears), "swap" (a new Viewport reads them and      *)
(* ToastImpl starts or stops its timer when it listens to it), "early"      *)
(* (no timer without a Viewport), "esc" (one call of onEscapeKeyDown).      *)
(* Fix = {} is the library as released.                                     *)
(*                                                                          *)
(* Not modelled: swipe (pointerStart/Move/End), the announcer, the focus    *)
(* proxies and Tab order, the hotkey beyond focusing the viewport (foc),    *)
(* the layer stack of DismissableLayer (one toast), the exit animation      *)
(* beyond ForceMount, the order in which a browser fires focusout, blur     *)
(* and focus together, several toasts, a `type`.                            *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS MaxEvents, MaxNow, Dur,
          LateViewport,    \* the page renders the Viewport after the Toast
          Controlled,      \* the page owns `open`
          ForceMount,
          Hover, Focus, Blur, Remount, Hide, DurChange, Esc,
          Fix              \* a set of the changes in docs/bugs-found/radix-toast.md

Fx(n) == n \in Fix
Inf == 99
Fin(d) == d # Inf
Minus(a, b) == IF a = Inf THEN Inf ELSE a - b
T0 == 10

App == Element("App", NoProps)

World == [now |-> T0,
          timer |-> [on |-> FALSE, at |-> 0],    \* closeTimerRef
          ptr |-> FALSE, foc |-> FALSE, win |-> TRUE,
          paused |-> FALSE,                      \* isClosePausedRef.current
          vpM |-> 0,                             \* the Viewport node that is mounted
          vpL |-> 0,                             \* the node the wrapper listeners are on
          tL |-> 0,                              \* the node ToastImpl listens on
          sig |-> "",                            \* a CustomEvent being dispatched
          disp |-> FALSE, opn |-> FALSE,         \* a toast is on screen, and open
          acc |-> 0, early |-> FALSE,
          closes |-> 0,                          \* onOpenChange(false) calls
          escCalls |-> 0, escPress |-> 0,
          events |-> 0, fired |-> 0]

Held(w) == w.ptr \/ w.foc \/ ~w.win
Due(w) == w.timer.on /\ w.now >= w.timer.at

Has(t) == Instances(t) # {}
\* The root: it mounts once, so its path and generation are fixed.
AppId == [path |-> <<[k |-> NoKey, i |-> 1]>>, gen |-> 1]
Inst(t) == LET p == CHOOSE p \in Instances(t) : TRUE IN [path |-> p, gen |-> tree[p].gen]
ImplP == CHOOSE p \in Instances("Impl") : TRUE
RootP == CHOOSE p \in Instances("Toast") : TRUE

View(type, props, state, w) ==
    CASE type = "App" ->
         LET ev(on, name) == IF on THEN {name} ELSE {}
         IN Output(<<IF state.showVp
                     THEN KeyedElement("Viewport", "vp" \o ToString(state.vpKey),
                                       [id |-> state.vpKey, has |-> state.count > 0])
                     ELSE Hole,
                     IF state.showToast
                     THEN Element("Toast", [ctl |-> Controlled, open |-> state.open,
                                            dur |-> state.dur, vp |-> state.vp])
                     ELSE Hole>>,
                   <<>>,
                   \* Every handler of this render. The world may have changed since
                   \* (a render is not redone for it), so Act checks what the user could
                   \* do now, and does nothing if it is not possible.
                   {"tick"} \cup
                   ev(Hover, "pmove") \cup ev(Hover, "pleave") \cup
                   ev(Focus, "fin") \cup ev(Focus, "fout") \cup
                   ev(Blur, "wblur") \cup ev(Blur, "wfocus") \cup
                   ev(Remount, "remountVp") \cup ev(Remount, "toggleVp") \cup
                   ev(Hide, "toggleToast") \cup ev(DurChange, "setDur") \cup
                   ev(Controlled, "appOpen") \cup ev(Controlled, "appClose"))
      [] type = "Viewport" ->
         Output(<<>>,
                <<LayoutEffect("attach", <<>>),                  \* composedRefs, :215
                  PassiveEffect("listen", <<props.has>>)>>,      \* :249
                {})
      [] type = "Toast" ->
         LET o == IF props.ctl THEN props.open ELSE state.open
         IN Output(<<IF o \/ ForceMount
                     THEN Element("Impl", [open |-> o, dur |-> props.dur, vp |-> props.vp])
                     ELSE Hole>>,
                   <<PassiveEffect("chg", <<state.open>>)>>,     \* useUncontrolledState
                   {})
      [] type = "Impl" ->
         Output(<<>>,
                <<LayoutEffect("track", <<props.vp, props.open>>),
                  PassiveEffect("listen", <<props.vp, props.dur>>),    \* :584
                  PassiveEffect("open", IF Fx("early") THEN <<props.open, props.dur, props.vp # 0>>
                                        ELSE <<props.open, props.dur>>),    \* :606
                  PassiveEffect("clear", <<>>),                        \* :623
                  PassiveEffect("count", <<>>)>>,                      \* :629
                {"pause", "resume", "fire"} \cup (IF Esc THEN {"escIn", "escOut"} ELSE {}))

Hooks(type, props) ==
    CASE type = "App" ->
           [vp |-> 0, count |-> 0, showVp |-> ~LateViewport, vpKey |-> 1,
            showToast |-> TRUE, dur |-> Dur, open |-> TRUE]
      [] type = "Toast" -> [open |-> TRUE]
      [] OTHER -> [none |-> 0]

Upd(fn, v, a) == IF fn = "inc" THEN v + a ELSE v

----------------------------------------------------------------------------
\* The pieces of one Act: a world and the updates that go with it.
Ups(w, ups) == Result(w, ups, <<>>)

\* startTimer(d) (:572): clearTimeout; stop if !d or d is not finite; else
\* the start time and the timeout.
StartTimer(w, d, self) ==
    LET w0 == [w EXCEPT !.timer.on = FALSE]
    IN IF ~Fin(d) \/ (d = 0 /\ ~Fx("zero")) THEN Ups(w0, <<>>)
       ELSE Ups([w0 EXCEPT !.timer = [on |-> TRUE, at |-> w.now + d]],
                <<SetRef(self, "start", w.now)>>)

\* handleClose (:564): onClose, which is setOpen(false) of useControllableState.
\* Controlled: onOpenChange(false), and the page sets `open`.
Close(w) ==
    IF Controlled
    THEN IF PropsOf(RootP).open
         THEN Ups([w EXCEPT !.closes = @ + 1], <<Set(AppId, "open", FALSE)>>)
         ELSE Ups(w, <<>>)
    ELSE Ups(w, <<Set(Inst("Toast"), "open", FALSE)>>)

\* handlePause of the Viewport (:257), handleResume (:265): the flag, and the
\* CustomEvent to the listeners on the same node.
SigTo(w, s) == IF w.tL # 0 /\ w.tL = w.vpL THEN s ELSE ""
HandlePause(w) ==
    IF w.vpL # 0 /\ ~w.paused THEN [w EXCEPT !.paused = TRUE, !.sig = SigTo(w, "pause")] ELSE w
HandleResume(w) ==
    IF w.vpL # 0 /\ w.paused /\ ~(Fx("held") /\ Held(w)) THEN [w EXCEPT !.paused = FALSE, !.sig = SigTo(w, "resume")] ELSE w

Act(type, action, ctx, w) ==
    LET bump == [w EXCEPT !.events = @ + 1]
    IN CASE type = "App" ->
         LET Go(ok, w2, ups) == IF w.sig = "" /\ w.events < MaxEvents /\ ok THEN Ups(w2, ups) ELSE Nothing(w)
             vpOn == ctx.state.showVp
         IN (CASE action = <<"event", "tick">> ->
                   \* a tick is one unit of time; the toast has it if it is open, on
                   \* the screen and not held
                   LET ideal == w.disp /\ w.opn /\ ~Held(w) /\ Fin(ctx.state.dur)
                   IN IF w.sig # "" \/ w.now >= T0 + MaxNow \/ Due(w) THEN Nothing(w)
                      ELSE Nothing([w EXCEPT !.now = @ + 1, !.acc = IF ideal THEN @ + 1 ELSE @])
              \* The pointer is over a toast; the listeners of the wrapper run if they are on.
              [] action = <<"event", "pmove">> ->
                   Go(w.disp /\ ~w.ptr, HandlePause([bump EXCEPT !.ptr = TRUE]), <<>>)
              [] action = <<"event", "pleave">> ->
                   LET w1 == [bump EXCEPT !.ptr = FALSE]
                   IN Go(w.ptr, IF w1.foc THEN w1 ELSE HandleResume(w1), <<>>)
              [] action = <<"event", "fin">> ->
                   Go(w.vpM # 0 /\ ~w.foc, HandlePause([bump EXCEPT !.foc = TRUE]), <<>>)
              [] action = <<"event", "fout">> ->
                   Go(w.foc, HandleResume([bump EXCEPT !.foc = FALSE]), <<>>)
              [] action = <<"event", "wblur">> ->
                   Go(w.win, HandlePause([bump EXCEPT !.win = FALSE]), <<>>)
              [] action = <<"event", "wfocus">> ->
                   Go(~w.win, HandleResume([bump EXCEPT !.win = TRUE]), <<>>)
              [] action = <<"event", "remountVp">> ->
                   \* a new viewport node: the pointer and the focus are no longer in it
                   Go(vpOn, [bump EXCEPT !.ptr = FALSE, !.foc = FALSE],
                      <<Set(ctx.self, "vpKey", ctx.state.vpKey + 1)>>)
              [] action = <<"event", "toggleVp">> ->
                   Go(TRUE, IF vpOn THEN [bump EXCEPT !.ptr = FALSE, !.foc = FALSE] ELSE bump,
                      <<Set(ctx.self, "showVp", ~vpOn),
                        Set(ctx.self, "vpKey", ctx.state.vpKey + 1)>>)
              [] action = <<"event", "toggleToast">> ->
                   Go(TRUE, bump, <<Set(ctx.self, "showToast", ~ctx.state.showToast),
                                    Set(ctx.self, "open", TRUE)>>)
              [] action = <<"event", "setDur">> ->
                   Go(TRUE, bump, <<Set(ctx.self, "dur", IF ctx.state.dur = Inf THEN Dur ELSE Inf)>>)
              [] action = <<"event", "appOpen">> ->
                   Go(ctx.state.showToast, bump, <<Set(ctx.self, "open", TRUE)>>)
              [] action = <<"event", "appClose">> ->
                   Go(ctx.state.showToast, bump, <<Set(ctx.self, "open", FALSE)>>))
      [] type = "Viewport" ->
         (CASE action = <<"setup", "attach">> ->
                Ups([w EXCEPT !.vpM = ctx.props.id],
                    <<Transition(Set(AppId, "vp", ctx.props.id))>>)
           [] action = <<"cleanup", "attach">> ->
                Ups([w EXCEPT !.vpM = IF @ = ctx.props.id THEN 0 ELSE @],
                    <<Transition(Set(AppId, "vp", 0))>>)
           [] action = <<"setup", "listen">> ->
                \* if (!hasToasts) isClosePausedRef.current = false;
                \* if (hasToasts && wrapper && viewport) { addEventListener ... }
                IF ctx.props.has THEN Nothing([w EXCEPT !.vpL = ctx.props.id,
                                                       !.paused = IF Fx("swap") THEN Held(w) ELSE IF Fx("mount") THEN @ \/ Held(w) ELSE @])
                ELSE Nothing([w EXCEPT !.paused = FALSE])
           [] action = <<"cleanup", "listen">> ->
                IF ctx.props.has THEN Nothing([w EXCEPT !.vpL = 0]) ELSE Nothing(w))
      [] type = "Toast" ->
         (CASE action = <<"setup", "chg">> ->
                \* useUncontrolledState: if (prevValueRef.current !== value) onChange(value)
                IF ReadRef(ctx, "prev", TRUE) # ctx.state.open
                THEN Ups([w EXCEPT !.closes = @ + IF ctx.state.open THEN 0 ELSE 1],
                         <<SetRef(ctx.self, "prev", ctx.state.open)>>)
                ELSE Nothing(w)
           [] action = <<"cleanup", "chg">> -> Nothing(w))
      [] type = "Impl" ->
         (CASE action = <<"setup", "track">> ->
                Nothing([w EXCEPT !.disp = ctx.props.vp # 0, !.opn = ctx.props.open])
           [] action = <<"cleanup", "track">> -> Nothing([w EXCEPT !.disp = FALSE, !.opn = FALSE])
           [] action = <<"setup", "listen">> ->
                \* Fix "swap": on listening to a viewport, start or stop the timer by what the user
                \* is doing now (the Viewport's effect has just set the flag).
                LET w1 == [w EXCEPT !.tL = ctx.props.vp]
                IN IF ctx.props.vp = 0 THEN Nothing(w)
                   ELSE IF ~Fx("swap") \/ ~ctx.props.open THEN Nothing(w1)
                   ELSE IF w.paused \/ Held(w) THEN Nothing([w1 EXCEPT !.timer.on = FALSE])
                   ELSE StartTimer(w1, ReadRef(ctx, "rem", ctx.props.dur), ctx.self)
           [] action = <<"cleanup", "listen">> ->
                IF ctx.props.vp # 0 THEN Nothing([w EXCEPT !.tL = 0]) ELSE Nothing(w)
           [] action = <<"setup", "open">> ->
                \* closeTimerRemainingTimeRef.current = duration;
                \* if (open && !isClosePausedRef.current) startTimer(duration);
                LET w1 == [w EXCEPT !.acc = 0]
                    go == ctx.props.open /\ ~w.paused
                          /\ ~((Fx("mount") /\ Held(w)) \/ (Fx("early") /\ ctx.props.vp = 0))
                    s == IF go THEN StartTimer(w1, ctx.props.dur, ctx.self)
                         ELSE Ups([w1 EXCEPT !.timer.on = IF Fx("early") \/ Fx("mount") THEN FALSE ELSE @], <<>>)
                IN Result(s.world, <<SetRef(ctx.self, "rem", ctx.props.dur)>> \o s.updates, <<>>)
           [] action = <<"cleanup", "open">> -> Nothing(w)
           [] action = <<"setup", "clear">> -> Nothing(w)
           [] action = <<"cleanup", "clear">> -> Nothing([w EXCEPT !.timer.on = FALSE])
           [] action = <<"setup", "count">> ->
                Ups(w, <<Transition(Update(AppId, "count", "inc", 1))>>)
           [] action = <<"cleanup", "count">> ->
                Ups(w, <<Transition(Update(AppId, "count", "inc", -1))>>)
           [] action = <<"event", "pause">> /\ w.sig # "pause" -> Nothing(w)
           [] action = <<"event", "resume">> /\ w.sig # "resume" -> Nothing(w)
           [] action = <<"event", "fire">> /\ (w.sig # "" \/ ~Due(w)) -> Nothing(w)
           [] action \in {<<"event", "escIn">>, <<"event", "escOut">>}
                /\ (w.sig # "" \/ w.events >= MaxEvents \/ ctx.props.vp = 0
                    \/ (action[2] = "escIn") # w.foc) -> Nothing(w)
           [] action = <<"event", "pause">> ->
                \* handlePause (:591)
                LET elapsed == w.now - ReadRef(ctx, "start", 0)
                    rem == Minus(ReadRef(ctx, "rem", ctx.props.dur), elapsed)
                IN Ups([w EXCEPT !.timer.on = FALSE, !.sig = ""], <<SetRef(ctx.self, "rem", rem)>>)
           [] action = <<"event", "resume">> ->
                \* handleResume (:587)
                IF Fx("early") /\ ctx.props.vp = 0 THEN Nothing([w EXCEPT !.sig = ""])
                ELSE StartTimer([w EXCEPT !.sig = ""], ReadRef(ctx, "rem", ctx.props.dur), ctx.self)
           [] action = <<"event", "fire">> ->
                LET w1 == [w EXCEPT !.timer.on = FALSE, !.fired = @ + 1,
                                    !.early = @ \/ (w.opn /\ w.acc < ctx.props.dur)]
                IN Close(w1)
           [] action = <<"event", "escIn">> ->
                \* Escape with focus in the toast: DismissableLayer calls onEscapeKeyDown (:688),
                \* then the li's onKeyDown calls it again (:712)
                Close([bump EXCEPT !.escPress = @ + 1, !.escCalls = @ + IF Fx("esc") THEN 1 ELSE 2])
           [] action = <<"event", "escOut">> ->
                Close([bump EXCEPT !.escPress = @ + 1, !.escCalls = @ + 1]))

----------------------------------------------------------------------------
\* What must hold, at rest (React has nothing left to do, no event is half-dispatched).
Rest == Quiescent /\ world.sig = ""

\* The timer does not run while the user holds the toast: hovered, focused, or the window blurred.
NotRunningWhileHeld == Rest => (world.timer.on => ~Held(world))

\* A toast that is open, on the screen and not held has a timer, if its duration is finite.
Shown == Has("Impl") /\ world.disp /\ world.opn
NotStuck ==
    Rest => ((Shown /\ ~Held(world) /\ Fin(PropsOf(ImplP).dur)) => world.timer.on)

\* An open toast is not closed by its timer before it has had its duration on screen, unheld.
\* (A timer that fires for a toast that is already closed, ForceMount, closes nothing.)
NoEarlyClose == ~world.early

\* onEscapeKeyDown is called once for each Escape.
EscapeOnce == world.escCalls <= world.escPress

\* No timer and no listener outlives ToastImpl.
NoTimerAfterUnmount == Rest => (~Has("Impl") => (~world.timer.on /\ world.tL = 0))

\* toastCount is the number of ToastImpl that are mounted.
CountMatches == Rest => (StateOf(AppId.path).count = Cardinality(Instances("Impl")))

\* Time passes, a timer fires and the user acts only when React has nothing left to do:
\* a render, a commit and its effects take less than the millisecond a tick stands for,
\* and the user does not act between a toast's first render and the commit of its
\* count (React runs both transitions of one commit in one batch).
TimeWaits ==
    (world'.now # world.now \/ world'.fired # world.fired \/ world'.events # world.events)
       => Quiescent

Small == Bounded(4, 0)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world]
=============================================================================

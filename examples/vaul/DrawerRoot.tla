------------------------------ MODULE DrawerRoot ------------------------------
(***************************************************************************)
(* <Drawer.Root> of vaul 1.1.2 (src/index.tsx, src/use-controllable-state.ts, *)
(* src/use-position-fixed.ts), with what it does to the outside: the        *)
(* callbacks onOpenChange and onAnimationEnd, the scroll lock of the body,  *)
(* the parent of a Drawer.NestedRoot, and the timers of closeDrawer.        *)
(*                                                                          *)
(* App is the page. It has `open` for each drawer (A, and B when Drawers=2) *)
(* and passes it as the `open` prop when Controlled = TRUE; uncontrolled,   *)
(* the drawer keeps its own state. The user's actions are the ones of the   *)
(* Radix Dialog under vaul: "trigger" (Drawer.Trigger click, Radix calls    *)
(* onOpenChange(true)) and "dismiss" (Escape, overlay click, Drawer.Close:  *)
(* onOpenChange(false)). The page can also set `open` itself (appOpenX,     *)
(* appCloseX, Controlled only) and can hide and show the drawers.           *)
(*                                                                          *)
(* The model has the code's three ways to change `isOpen`:                  *)
(*  1. uncontrolled: setUncontrolledProp, and onChange runs in an effect    *)
(*     when the value differs from prevValueRef (useUncontrolledState);     *)
(*  2. controlled, from inside: setValue calls handleChange at once;        *)
(*  3. controlled, from the page: the prop changes and nothing calls        *)
(*     onChange.                                                            *)
(* onChange of Root is Notify below: onOpenChange, restorePositionSetting,  *)
(* the onAnimationEnd timer (TRANSITIONS.DURATION). The Radix handler that  *)
(* vaul passes to DialogPrimitive.Root is the cases "trigger" and "dismiss";*)
(* "dismiss" runs closeDrawer(true): onClose, and the snap point timer.     *)
(*                                                                          *)
(* usePositionFixed is the "pos" effect: setPositionFixed and               *)
(* restorePositionSetting, around the module level previousBodyPosition     *)
(* (world.saved) that every drawer shares. Its `hasBeenOpened` is set only  *)
(* by the Radix handler. The model takes the browser to be Safari, the only *)
(* one where this code does anything. "mount" has the cleanup of the effect *)
(* on [modal, restorePositionSetting]. Nested = TRUE makes the drawer a     *)
(* Drawer.NestedRoot: its onOpenChange(true) scales the parent               *)
(* (onNestedOpenChange) and onClose of closeDrawer restores it              *)
(* (world.scaled).                                                          *)
(*                                                                          *)
(* "track" is not in vaul. It records, in the world, what is committed:     *)
(* which drawers are open, and how many closes were committed.              *)
(*                                                                          *)
(* Fixed = TRUE is the change in docs/bugs-found/vaul.md: onChange runs on  *)
(* every change of `isOpen` (an effect, as in the uncontrolled case), a     *)
(* drawer that is open has been opened, the position is restored only when  *)
(* no drawer is open, timers are cancelled on unmount, and the snap point   *)
(* timer does nothing for a drawer that is open again, and a nested drawer  *)
(* scales its parent in an effect that restores it in its cleanup.          *)
(*                                                                          *)
(* Not modelled: dragging, snap points themselves (the timer only calls    *)
(* the page's setActiveSnapPoint), modal = false, noBodyStyles, defaultOpen,*)
(* the CSS and the exit animation of Radix's Presence, usePreventScroll     *)
(* (iOS), scale of the background, and what the parent's transform         *)
(* looks like (only whether it is scaled).                                  *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS Controlled, Drawers, Nested, MaxEvents, Fixed

Ids == IF Drawers = 2 THEN {"A", "B"} ELSE {"A"}
Both == [i \in {"A", "B"} |-> FALSE]
EvId == [appOpenA |-> "A", appCloseA |-> "A", appOpenB |-> "B", appCloseB |-> "B"]

App == Element("Page", NoProps)
World == [mounted |-> {},                 \* drawers that are mounted
          open |-> {},                    \* drawers that are committed open
          last |-> Both,                  \* the last committed isOpen, by drawer
          prev |-> Both,                  \* prevValueRef of useUncontrolledState
          saved |-> FALSE,                \* previousBodyPosition !== null
          locked |-> FALSE,               \* body is position: fixed
          scaled |-> FALSE,               \* the parent drawer is scaled down
          closeCommitted |-> 0,           \* closes that were committed
          closeNotified |-> 0,            \* closes that onChange saw
          resetWhileOpen |-> FALSE,       \* setActiveSnapPoint(snapPoints[0]) of an open drawer
          late |-> FALSE,                 \* a timer called the page after unmount
          events |-> 0]

AppId == LET p == CHOOSE p \in Instances("Page") : TRUE IN [path |-> p, gen |-> tree[p].gen]
IsOpen(props, state) == IF props.ctl THEN props.open ELSE state.isOpen

View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.show
                  THEN Element("Drawer", [id |-> "A", nested |-> Nested,
                                          ctl |-> Controlled, open |-> state.openA])
                  ELSE Hole,
                  IF state.show /\ Drawers = 2
                  THEN Element("Drawer", [id |-> "B", nested |-> Nested,
                                          ctl |-> Controlled, open |-> state.openB])
                  ELSE Hole>>,
                <<>>,
                IF w.events >= MaxEvents THEN {}
                ELSE {"hide"} \cup {"show"} \cup
                     (IF Controlled /\ state.show
                      THEN {"appOpenA", "appCloseA"} \cup IF Drawers = 2 THEN {"appOpenB", "appCloseB"} ELSE {}
                      ELSE {}))
    ELSE LET o == IsOpen(props, state) IN
         Output(<<>>,
                <<PassiveEffect("mount", <<>>),
                  PassiveEffect("track", <<o>>)>> \o
                (IF Controlled /\ ~Fixed THEN <<>> ELSE <<PassiveEffect("chg", <<o>>)>>) \o
                <<PassiveEffect("pos", <<o, state.been \/ (Fixed /\ o), props.nested>>)>>,
                IF w.events >= MaxEvents THEN {} ELSE IF o THEN {"dismiss"} ELSE {"trigger"})

Hooks(type, props) ==
    IF type = "Page" THEN [show |-> TRUE, openA |-> FALSE, openB |-> FALSE]
    ELSE [isOpen |-> FALSE, been |-> FALSE]

----------------------------------------------------------------------------
\* The pieces of one Act: a step [w, ups, tasks], composed with Then.
Step(w) == [w |-> w, ups |-> <<>>, tasks |-> <<>>]
Then(s, F(_)) ==
    LET t == F(s.w) IN [w |-> t.w, ups |-> s.ups \o t.ups, tasks |-> s.tasks \o t.tasks]
Out(s) == Result(s.w, s.ups, s.tasks)

\* restorePositionSetting(). Fixed: only when no other drawer is open.
Restore(w, id) ==
    IF w.saved /\ (~Fixed \/ (w.open \ {id}) = {}) THEN [w EXCEPT !.saved = FALSE, !.locked = FALSE] ELSE w
\* setPositionFixed(): if (previousBodyPosition === null && isOpen && !noBodyStyles)
SetFixed(w) == IF ~w.saved THEN [w EXCEPT !.saved = TRUE, !.locked = TRUE] ELSE w

\* onChange(o) of Root: onOpenChange?.(o) (and NestedRoot's onNestedOpenChange(o)),
\* restorePositionSetting() when !o && !nested, setTimeout(onAnimationEnd, 500).
Notify(props, o, w) ==
    LET w1 == IF ~o THEN [w EXCEPT !.closeNotified = @ + 1] ELSE w
        w2 == IF ~o /\ ~props.nested THEN Restore(w1, props.id) ELSE w1
        w3 == IF props.nested /\ (o \/ Fixed) THEN [w2 EXCEPT !.scaled = o] ELSE w2
    IN [w |-> w3, ups |-> <<>>, tasks |-> <<Task("animEnd", [id |-> props.id, o |-> o])>>]

\* setIsOpen(v) of useControllableState, with the page's onOpenChange that sets `open`.
SetOpen(ctx, v, w) ==
    LET props == ctx.props
    IN IF props.ctl
       THEN IF v = props.open THEN Step(w)
            ELSE LET up == <<Set(AppId, "open" \o props.id, v)>>
                 IN IF Fixed THEN [Step(w) EXCEPT !.ups = up]    \* onChange runs in the effect
                    ELSE [Notify(props, v, w) EXCEPT !.ups = up]
       ELSE [Step(w) EXCEPT !.ups = <<Set(ctx.self, "isOpen", v)>>]

Act(type, action, ctx, w) ==
    LET bump == [w EXCEPT !.events = @ + 1]
    IN IF action[1] = "event" /\ w.events >= MaxEvents THEN Nothing(w)  \* a handler of an old render
       ELSE IF type = "Page" THEN
         CASE action = <<"event", "hide">> ->
                \* the drawers unmount (their refs go with them); timers are still in flight
                Result([bump EXCEPT !.last = Both, !.prev = Both], <<Set(ctx.self, "show", FALSE)>>, <<>>)
           [] action = <<"event", "show">> ->
                Result(bump, <<Set(ctx.self, "show", TRUE)>>, <<>>)
           [] action[1] = "event" /\ action[2] \in DOMAIN EvId ->
                LET f == "open" \o EvId[action[2]]
                    v == action[2] \in {"appOpenA", "appOpenB"}
                IN Result(bump, <<Set(ctx.self, f, v)>>, <<>>)
       ELSE
         LET id == ctx.props.id
             o == IsOpen(ctx.props, ctx.state)
         IN CASE action = <<"setup", "mount">> -> Nothing([w EXCEPT !.mounted = @ \cup {id}])
               [] action = <<"cleanup", "mount">> ->
                    \* unmount: the effect on [modal, restorePositionSetting] restores
                    \* the position unless another drawer is in the DOM
                    LET w1 == [w EXCEPT !.mounted = @ \ {id}]
                        w2 == IF (w.open \ {id}) = {} THEN Restore(w1, id) ELSE w1
                    IN IF Fixed
                       THEN Cancel(Result(w2, <<>>, <<>>),
                                   {Task("animEnd", [id |-> id, o |-> TRUE]),
                                    Task("animEnd", [id |-> id, o |-> FALSE]),
                                    Task("snap", id)})
                       ELSE Nothing(w2)
            [] action = <<"setup", "track">> ->
                    Nothing([w EXCEPT !.open = IF o THEN @ \cup {id} ELSE @ \ {id},
                                      !.last[id] = o,
                                      !.closeCommitted = @ + (IF w.last[id] /\ ~o THEN 1 ELSE 0)])
            [] action = <<"cleanup", "track">> -> Nothing([w EXCEPT !.open = @ \ {id}])
            [] action = <<"setup", "chg">> ->
                    \* if (prevValueRef.current !== value) { handleChange(value); ... }
                    \* Fixed: a nested drawer scales its parent while it is open, as an effect pair.
                    LET w0 == IF Fixed /\ ctx.props.nested THEN [w EXCEPT !.scaled = o] ELSE w
                    IN IF w0.prev[id] # o
                       THEN Out(Then(Step([w0 EXCEPT !.prev[id] = o]), LAMBDA w2 : Notify(ctx.props, o, w2)))
                       ELSE Nothing(w0)
            [] action = <<"cleanup", "chg">> ->
                    Nothing(IF Fixed /\ ctx.props.nested THEN [w EXCEPT !.scaled = FALSE] ELSE w)
            [] action = <<"setup", "pos">> ->
                    \* useEffect in usePositionFixed
                    LET been == ctx.state.been \/ (Fixed /\ o)
                    IN IF ctx.props.nested \/ ~been THEN Nothing(w)
                       ELSE IF o THEN Nothing(SetFixed(w)) ELSE Nothing(Restore(w, id))
            [] action = <<"cleanup", "pos">> -> Nothing(w)
            [] action = <<"event", "trigger">> ->
                    \* DialogPrimitive.Root onOpenChange(true): setHasBeenOpened(true); setIsOpen(true)
                    LET s == SetOpen(ctx, TRUE, bump)
                    IN Result(s.w, <<Set(ctx.self, "been", TRUE)>> \o s.ups, s.tasks)
            [] action = <<"event", "dismiss">> ->
                    \* onOpenChange(false): closeDrawer(true): onClose(); setTimeout(snap point reset);
                    \* then setIsOpen(false)
                    LET w1 == IF ctx.props.nested THEN [bump EXCEPT !.scaled = FALSE] ELSE bump
                        s == SetOpen(ctx, FALSE, w1)
                    IN Result(s.w, s.ups, <<Task("snap", id)>> \o s.tasks)
            [] action[1] = "task" /\ action[2] = "animEnd" ->
                    \* onAnimationEnd?.(o)
                    Nothing([w EXCEPT !.late = @ \/ id \notin w.mounted])
            [] action[1] = "task" /\ action[2] = "snap" ->
                    \* setActiveSnapPoint(snapPoints[0]). Fixed: not for a drawer that is open again.
                    IF Fixed /\ id \in w.open THEN Nothing(w)
                    ELSE Nothing([w EXCEPT !.resetWhileOpen = @ \/ id \in w.open,
                                           !.late = @ \/ id \notin w.mounted])

----------------------------------------------------------------------------
\* What must hold, at rest.

\* Every close that was committed was seen by onChange, so onAnimationEnd
\* is called for it, as documented.
EveryCloseAnnounced == Quiescent => world.closeNotified = world.closeCommitted

\* While a drawer is open, the body is locked.
LockedWhileOpen == (~Nested /\ Quiescent) => (world.open # {} => world.locked)

\* The body is not left locked when nothing is open.
UnlockedWhenClosed == Quiescent => (world.open = {} => ~world.locked)

\* The parent of a nested drawer is back when it closed, and scaled when it is open.
ParentRestored == (Nested /\ Quiescent) => (world.open = {} => ~world.scaled)
ParentScaled == (Nested /\ Quiescent) => (world.open # {} => world.scaled)

\* The snap point is not reset under a drawer that is open.
NoResetWhileOpen == ~world.resetWhileOpen

\* No timer calls the page's callbacks after the drawer unmounted.
NoCallbackAfterUnmount == ~world.late

Small == Bounded(3, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================

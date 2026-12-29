------------------------------ MODULE Presence ------------------------------
(***************************************************************************)
(* <Presence present={open}> of @radix-ui/react-presence 1.1.17            *)
(* (packages/react/presence/src/presence.tsx and use-state-machine.tsx,    *)
(* commit ae67d893d5baa65cd3fd155447dce618f0ab3802). Line numbers in       *)
(* comments are those of that commit. No code is copied.                   *)
(*                                                                          *)
(* The consumer is a Dialog-like page: <Presence present={open}> around a    *)
(* content whose `data-state` is open or closed from the same `open`, and   *)
(* whose CSS names an animation for each state (enter, exit). The page can *)
(* toggle `open`, give the content a new key (a new DOM node, so the ref     *)
(* callback runs again), and unmount the Presence.                         *)
(*                                                                          *)
(* In the model:                                                           *)
(*  - usePresence's refs are fields of the world: mounted, animationCleanup *)
(*    (lis: the node that has the three listeners), styles (the node), the   *)
(*    two animation-name refs, prevPresent, and stateRef (sref).            *)
(*  - The DOM is world.node, its data-state ds, and the one CSS animation   *)
(*    that runs on it, world.run. A change of data-state cancels the        *)
(*    running animation (animationcancel) and starts the animation of the  *)
(*    new state (animationstart); a running animation ends by itself       *)
(*    (animationend). The browser dispatches events in order, one task      *)
(*    each; their time is not modelled, so any of them can come before or   *)
(*    after a click or a render. The queueMicrotask of the ref callback runs *)
(*    before them (each task and click starts by running it, see Flush).    *)
(*  - getComputedStyle(node).animationName is the animation of the node's   *)
(*    data-state: "fade" for open, ExitName for closed. When the exit        *)
(*    animation is called "fadeOut", the enter name "fade" is a substring    *)
(*    of it (Prefix = TRUE), which is what `String.includes` tests.         *)
(*  - ExitAnim = FALSE: the closed state has no animation ("none").          *)
(*                                                                          *)
(* Not modelled: display: none, animation-fill-mode (the flash fix),        *)
(* animation delays and durations (an animation ends at any time), several  *)
(* animations on one node, children given as a function (forceMount), the   *)
(* refs of the child that are composed with the ref (useStableComposedRefs), *)
(* the ownerWindow of another document, CSS.escape (names need no escaping).*)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS
    EnterAnim,   \* the open state has an animation, "fade"
    ExitAnim,    \* the closed state has one
    Prefix,      \* the exit animation is "fadeOut", the enter one "fade" is a substring of it
    Rekey,       \* the page may give the content a new key
    CanUnmount,  \* the page may remove the Presence
    MaxEvents,   \* how many times the page toggles, rekeys or unmounts
    Fixed        \* the change described in docs/bugs-found/radix-presence.md: see IsCurrent

App == Element("Page", NoProps)

NoRun == [id |-> 0, name |-> "none"]
Und == "undefined"

World == [node |-> 0, nid |-> 0, ds |-> FALSE, run |-> NoRun,   \* DOM: node, data-state, running animation
          q |-> <<>>, nt |-> 0,                                  \* events the browser will dispatch, task ids
          lis |-> 0, styles |-> 0,                               \* animationCleanupRef, stylesRef: a node, or 0
          mounted |-> FALSE, sref |-> "mounted", prevPresent |-> TRUE,
          prevAnim |-> "none", mountAnim |-> Und,
          micro |-> 0, pself |-> 0,                              \* queueMicrotask callbacks not yet run; the Presence's instance
          cut |-> FALSE,                                         \* ANIMATION_END while the exit animation still ran
          n |-> 0]

\* The CSS: animation-name of each data-state.
ExitName == IF ~ExitAnim THEN "none" ELSE IF Prefix THEN "fadeOut" ELSE "hide"
NameFor(ds) == IF ds THEN (IF EnterAnim THEN "fade" ELSE "none") ELSE ExitName

\* getAnimationName(styles), presence.tsx:288
Name(w) == IF w.styles = 0 THEN "none" ELSE NameFor(w.ds)

\* currentAnimationName.includes(CSS.escape(event.animationName)), presence.tsx:134.
\* String.prototype.includes is a substring test: "fadeOut" includes "fade".
Includes(current, ev) == current = ev \/ (current = "fadeOut" /\ ev = "fade")
\* Fixed = TRUE: the name is the whole name, and no animation of that name is still running on the node
\* (what node.getAnimations() tells), so a late event of an earlier animation is not taken for the current one.
IsCurrent(w, ev) == IF Fixed THEN Name(w) = ev /\ w.run.name # ev ELSE Includes(Name(w), ev)

\* PRESENCE_MACHINE, presence.tsx:30-41
Machine(s, e) ==
    CASE s = "mounted" /\ e = "UNMOUNT" -> "unmounted"
      [] s = "mounted" /\ e = "ANIMATION_OUT" -> "unmountSuspended"
      [] s = "unmountSuspended" /\ e = "MOUNT" -> "mounted"
      [] s = "unmountSuspended" /\ e = "ANIMATION_END" -> "unmounted"
      [] s = "unmounted" /\ e = "MOUNT" -> "mounted"
      [] OTHER -> "none"

\* send(event), use-state-machine.tsx:22-32. It reads stateRef, writes it, and sets state.
Send(w, self, e) ==
    LET next == Machine(w.sref, e)
    IN IF next = "none" THEN [w |-> w, ups |-> <<>>]
       ELSE [w |-> [w EXCEPT !.sref = next,
                             !.cut = @ \/ (e = "ANIMATION_END" /\ w.run # NoRun)],
             ups |-> <<Set(self, "st", next)>>]

\* The browser queues events and a task per event: <<w, tasks>>.
Emit(w, evs) ==
    [w |-> [w EXCEPT !.q = @ \o evs, !.nt = @ + Len(evs)],
     ts |-> [i \in DOMAIN evs |-> Task("deliver", w.nt + i)]]

\* The data-state of the node became ds: the running animation is cancelled when the name changes,
\* the animation of the new state starts.
Restyle(w, ds) ==
    LET old == NameFor(w.ds)  new == NameFor(ds)
        cancel == IF old # new /\ w.run # NoRun THEN <<<<"cancel", w.node, old>>>> ELSE <<>>
        start == IF old # new /\ new # "none" THEN <<<<"start", w.node, new>>>> ELSE <<>>
        id == w.nt + Len(cancel) + Len(start)
        w1 == [w EXCEPT !.ds = ds,
                        !.run = IF old = new THEN @ ELSE IF new = "none" THEN NoRun ELSE [id |-> id, name |-> new]]
        e == Emit(w1, cancel \o start)
    IN [w |-> e.w,
        ts |-> e.ts \o (IF old # new /\ new # "none" THEN <<Task("fin", id)>> ELSE <<>>)]

\* The microtask of the ref callback (presence.tsx:208-212) runs as soon as the JavaScript that queued it is done,
\* before the next task or event. So each task and click starts by running it, if it is still pending.
Flush(w) ==
    IF w.micro = 0 THEN [w |-> w, ups |-> <<>>]
    ELSE LET w1 == [w EXCEPT !.micro = 0]
         IN IF w1.mounted /\ w1.lis = 0 THEN Send(w1, w.pself, "ANIMATION_END")
            ELSE [w |-> w1, ups |-> <<>>]
WithFlush(w, f(_)) ==
    LET fl == Flush(w)  r == f(fl.w)
    IN [r EXCEPT !.updates = fl.ups \o @]

\* The Presence and its content, rendered by the page.
View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.shown
                  THEN Element("Presence", [present |-> state.open, k |-> state.k])
                  ELSE Hole>>,
                <<>>,
                IF w.n >= MaxEvents THEN {}
                ELSE {"toggle"} \cup (IF Rekey THEN {"rekey"} ELSE {})
                                 \cup (IF CanUnmount THEN {"close"} ELSE {}))
    ELSE \* Presence: children is the element, so it renders it only while isPresent (presence.tsx:15-21)
         Output(<<IF state.st \in {"mounted", "unmountSuspended"}
                  THEN [Host(RefCallback("ref", <<>>), <<>>) EXCEPT !.key = ToString(props.k)]
                  ELSE Hole>>,
                \* The page sets data-state, and the DOM changes before any effect of this commit.
                <<EveryRender(LayoutEffect("dom", <<>>)),
                  LayoutEffect("mount", <<>>),                    \* presence.tsx:54-62
                  PassiveEffect("prev", <<state.st>>),            \* :64-78
                  LayoutEffect("present", <<props.present>>)>>,   \* :80-120
                {})

Hooks(type, props) ==
    IF type = "Page" THEN [open |-> TRUE, k |-> 0, shown |-> TRUE]
    ELSE [st |-> IF props.present THEN "mounted" ELSE "unmounted"]   \* useStateMachine(initialState), use-state-machine.tsx:15-16

\* One step of the browser: the event reaches the listeners of the node, if it still has them.
Deliver(w, self, ev) ==
    IF w.lis # ev[2] THEN Nothing(w)
    ELSE IF ev[1] = "start"
    THEN Nothing([w EXCEPT !.prevAnim = Name(w)])                   \* handleAnimationStart, :169-174
    ELSE IF IsCurrent(w, ev[3])                                     \* handleAnimationEnd, :130-167
    THEN LET s == Send(w, self, "ANIMATION_END") IN Result(s.w, s.ups, <<>>)
    ELSE Nothing(w)

Act(type, action, ctx, w) ==
    IF type = "Page"
    THEN WithFlush(w, LAMBDA w1 :
         IF w1.n >= MaxEvents THEN Nothing(w1)       \* a handler the last render still offers
         ELSE IF action = <<"event", "toggle">> THEN Result([w1 EXCEPT !.n = @ + 1], <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
         ELSE IF action = <<"event", "rekey">> THEN Result([w1 EXCEPT !.n = @ + 1], <<Set(ctx.self, "k", 1 - ctx.state.k)>>, <<>>)
         ELSE IF action = <<"event", "close">> THEN Result([w1 EXCEPT !.n = @ + 1], <<Set(ctx.self, "shown", FALSE)>>, <<>>)
         ELSE Nothing(w1))
    ELSE
    CASE action = <<"setup", "dom">> ->
           IF w.node = 0 \/ w.ds = ctx.props.present THEN Nothing(w)
           ELSE LET r == Restyle(w, ctx.props.present) IN Result(r.w, <<>>, r.ts)
      \* The ref callback with the node, presence.tsx:190-205 (the listeners are added in subscribeToAnimation, :121-188)
      [] action = <<"setup", "ref">> ->
           LET w1 == [w EXCEPT !.lis = 0]                           \* animationCleanupRef.current?.() removes the listeners
               node == w.nid + 1
               w2 == [w1 EXCEPT !.nid = node, !.node = node, !.ds = ctx.props.present, !.run = NoRun,
                                !.styles = node, !.lis = node, !.pself = ctx.self,
                                !.mountAnim = NameFor(ctx.props.present)]   \* :241
               \* the node starts with the animation of its state: from "no animation" to it
               r == Restyle([w2 EXCEPT !.ds = ~ctx.props.present], ctx.props.present)
           IN Result(r.w, <<>>, r.ts)
      \* The ref callback with null, :206-215
      [] action = <<"cleanup", "ref">> ->
           Result([w EXCEPT !.lis = 0, !.styles = 0, !.node = 0, !.run = NoRun, !.micro = @ + 1, !.nt = @ + 1], <<>>, <<Task("micro", w.nt)>>)
      [] action = <<"setup", "mount">> ->
           IF w.lis = 0
           THEN LET s == Send([w EXCEPT !.mounted = TRUE], ctx.self, "ANIMATION_END") IN Result(s.w, s.ups, <<>>)
           ELSE Nothing([w EXCEPT !.mounted = TRUE])
      [] action = <<"cleanup", "mount">> -> Nothing([w EXCEPT !.mounted = FALSE])
      [] action = <<"setup", "prev">> ->
           IF ctx.state.st = "mounted"
           THEN Nothing([w EXCEPT !.prevAnim = IF w.mountAnim # Und THEN w.mountAnim ELSE Name(w),
                                  !.mountAnim = Und])
           ELSE Nothing([w EXCEPT !.prevAnim = "none"])
      [] action = <<"cleanup", "prev">> -> Nothing(w)
      [] action = <<"setup", "present">> ->
           LET present == ctx.props.present
           IN IF w.prevPresent = present THEN Nothing(w)
              ELSE LET cur == Name(w)
                       w1 == [w EXCEPT !.prevPresent = present]
                   IN IF present
                      THEN LET s == Send([w1 EXCEPT !.mountAnim = cur], ctx.self, "MOUNT") IN Result(s.w, s.ups, <<>>)
                      ELSE IF cur = "none"
                      THEN LET s == Send(w1, ctx.self, "UNMOUNT") IN Result(s.w, s.ups, <<>>)
                      ELSE IF w.prevAnim # cur                       \* isAnimating, with wasPresent
                      THEN LET s == Send(w1, ctx.self, "ANIMATION_OUT") IN Result(s.w, s.ups, <<>>)
                      ELSE LET s == Send(w1, ctx.self, "UNMOUNT") IN Result(s.w, s.ups, <<>>)
      [] action = <<"cleanup", "present">> -> Nothing(w)
      [] action[1] = "task" ->
           WithFlush(w, LAMBDA w1 :
             IF action[2] = "micro" THEN Nothing(w1)             \* it ran already, or it runs now (Flush)
             ELSE IF action[2] = "fin"
             THEN IF w1.run.id # action[3] THEN Nothing(w1)
                  ELSE LET e == Emit([w1 EXCEPT !.run = NoRun], <<<<"end", w1.node, w1.run.name>>>>)
                       IN Result(e.w, <<>>, e.ts)
             ELSE IF w1.q = <<>> THEN Nothing(w1)
             ELSE Deliver([w1 EXCEPT !.q = Tail(@)], ctx.self, Head(w1.q)))
      [] OTHER -> Nothing(w)

(***************************************************************************)
(* What must hold                                                           *)
(***************************************************************************)
Pres == Instances("Presence")
Page == Instances("Page")
\* Nothing is left to happen: React is idle and the browser has nothing to dispatch.
Settled == /\ Quiescent /\ tasks = <<>>
           /\ world.q = <<>> /\ world.micro = 0 /\ world.run = NoRun
PageOpen == \E p \in Page : StateOf(p).open

\* An exit animation ends the stay of the content: once it is over, the content is gone.
GoneAfterExit ==
    Settled => \A p \in Pres : (~PropsOf(p).present => StateOf(p).st = "unmounted")

\* While the page has it open, the content is on the screen.
ShownWhileOpen ==
    Settled => \A p \in Pres : (PropsOf(p).present => StateOf(p).st = "mounted" /\ world.node # 0)

\* The exit animation is not cut short: ANIMATION_END only comes when it has ended.
ExitNotCut == ~world.cut

\* stateRef is state.
RefIsState ==
    Quiescent => \A p \in Pres : world.sref = StateOf(p).st

\* The content has its listeners exactly as long as it is on the screen.
ListenersMatchNode ==
    Quiescent => (world.node = world.lis)

\* The Presence is gone: so are its listeners and its node.
NoLeakAfterUnmount ==
    (Quiescent /\ Pres = {}) => (world.lis = 0 /\ world.node = 0)

Small == Bounded(MaxEvents + 1, MaxEvents + 4)

Brief ==
    [page |-> {tree[p].state : p \in Page},
     presence |-> {<<tree[p].state.st, tree[p].el.props>> : p \in Pres},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================

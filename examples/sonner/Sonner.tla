------------------------------ MODULE Sonner ------------------------------
(***************************************************************************)
(* sonner 2.0.8 (src/state.ts, src/index.tsx): the toast store, <Toaster>   *)
(* and <Toast>. Callers use the store from outside React:                   *)
(*                                                                          *)
(*   toast(msg, {id})   toast.dismiss(id)   toast.dismiss()                 *)
(*                                                                          *)
(* The pieces, with the source line of each next to its case in Act:        *)
(*  Store (Observer):   toasts, dismissedToasts, pendingDismissals.         *)
(*  <Toaster>:          [toasts, heights, expanded, interacting]; one       *)
(*                      subscribe effect; a [toasts] effect that closes     *)
(*                      the stack when one toast is left.                   *)
(*  <Toast> per id:     [mounted, removed]; effects in hook order: mount,   *)
(*                      heights, layout (heights), timer, delete.           *)
(*                                                                          *)
(* An `obj` is the identity of a toast object: each update makes a new one,  *)
(* counted 1 to 4, and a dependency array on it sees every change.          *)
(*                                                                          *)
(* Time is made of tasks. "pub" is the setTimeout(0)+flushSync of a         *)
(* subscriber; timers of one delay fire in the order they were set, so the  *)
(* queue pubq is popped by the oldest. "srAF" is the store's                *)
(* requestAnimationFrame of dismiss, "draf" the Toaster's own one, "exit"   *)
(* the TIME_BEFORE_UNMOUNT timeout of deleteToast, "auto" the auto-close    *)
(* timer. Their delays are not modelled (React.tla issue 38): any order.    *)
(*                                                                          *)
(* A cancelAnimationFrame is a token in the world: a cancelled frame        *)
(* callback fires and does nothing.                                         *)
(*                                                                          *)
(* The state of <Toaster> is read by <Toast> children through props; a      *)
(* child updates the parent through the pointer w.tz that the subscribe     *)
(* effect saves (React.tla has no callback props, issue 76). An updater     *)
(* that has side effects (removeToast calls ToastState.dismiss inside       *)
(* setToasts, issue 74) is run at the call, from the mirror w.tv of what    *)
(* the Toaster's list holds.                                                *)
(*                                                                          *)
(* Ids are numbers. Id 1 has no duration (Infinity), id 2 the default       *)
(* duration. The constants say what the app and the user may do; see the    *)
(* README and docs/bugs-found/sonner.md.                                    *)
(*                                                                          *)
(* Two choices keep tasks in the order a browser runs them (issue 75):      *)
(* TasksWait, a task fires only when React has nothing left to do, and      *)
(* FramesWait, a frame callback does not overtake a due setTimeout(0).      *)
(*                                                                          *)
(* Not modelled: promise toasts, the length of the remaining time, swipe,   *)
(* useSonner, toasterId, positions, document.hidden, heights as numbers (a  *)
(* set of ids), the theme, the order of the heights.                        *)
(***************************************************************************)
EXTENDS React, FiniteSets, Sequences, TLC

CONSTANTS MaxOps,        \* store calls: toast(), dismiss()
          Ids,           \* the ids the app uses: {1}, {2} or {1, 2}
          MaxMounts, MaxTasks,   \* for Bounded
          DismissAll,    \* the app may call toast.dismiss() with no id
          CloseButton,   \* the user may click a toast's close button
          Pointer,       \* the user may hover, press, focus and use the hotkey
          FramesWait,    \* a frame callback never overtakes a setTimeout(0) that is due
          FrameGap       \* the Toaster's own rAF is a later frame than the store's

Key(i) == IF i = 1 THEN "t1" ELSE "t2"
Finite(i) == i = 2

App == Element("Toaster", NoProps)

World == [ops |-> 0,                      \* store calls so far, also the toast version
                    subs |-> 0, tz |-> 0,           \* subscribers; the <Toaster> instance
          st |-> [i \in Ids |-> 0],       \* ToastState.toasts: version, 0 = not there
          dism |-> [i \in Ids |-> FALSE], \* dismissedToasts
          pend |-> [i \in Ids |-> 0],     \* pendingDismissals: token of the rAF
          pubq |-> <<>>,                  \* publications waiting for their timer
          tv |-> [i \in Ids |-> 0],       \* the Toaster's list: 0 no, 1 yes, 2 with delete
          tm |-> [i \in Ids |-> FALSE],   \* an auto-close timer of the id is running
          lastOp |-> [i \in Ids |-> "none"], lastVer |-> [i \in Ids |-> 0],
          closed |-> [i \in Ids |-> FALSE],   \* auto-close or the close button, since the last toast()
          fired |-> FALSE, early |-> FALSE,   \* tasks fired; a frame overtook a timeout(0)
          hover |-> FALSE, focus |-> FALSE, held |-> FALSE]   \* the user

\* The Toaster's list and its updaters (setToasts(fn)).
Upd(fn, v, a) ==
    CASE fn = "upsert" ->
           IF \E k \in DOMAIN v : v[k].id = a.id
           THEN [k \in DOMAIN v |->
                    IF v[k].id = a.id THEN [v[k] EXCEPT !.ver = a.ver, !.obj = (@ % 4) + 1]
                    ELSE v[k]]
           ELSE <<[id |-> a.id, ver |-> a.ver, obj |-> 1, del |-> FALSE]>> \o v
      [] fn = "markDel" ->
           [k \in DOMAIN v |->
              IF v[k].id = a.id THEN [v[k] EXCEPT !.del = TRUE, !.obj = (@ % 4) + 1] ELSE v[k]]
      [] fn = "remove" -> SelectSeq(v, LAMBDA t : t.id # a)
      [] fn = "hAdd" -> v \cup {a}
      [] fn = "hDel" -> v \ {a}
      [] OTHER -> v

Active(w) == {i \in Ids : w.st[i] # 0 /\ ~w.dism[i]}

View(type, props, state, w) ==
    IF type = "Toaster"
    THEN Output([k \in DOMAIN state.toasts |->
                   KeyedElement("Toast", Key(state.toasts[k].id),
                                [id |-> state.toasts[k].id, ver |-> state.toasts[k].ver,
                                 obj |-> state.toasts[k].obj, del |-> state.toasts[k].del,
                                 expanded |-> state.expanded,
                                 interacting |-> state.interacting])],
                <<PassiveEffect("subscribe", <<>>),                       \* index.tsx:667
                  PassiveEffect("collapse", <<state.toasts>>)>>,          \* index.tsx:744
                {"create" \o ToString(i) : i \in Ids} \cup {"dismiss" \o ToString(i) : i \in Ids}
                  \cup (IF DismissAll THEN {"dismissAll"} ELSE {})
                  \cup (IF ~Pointer THEN {}
                        ELSE {"release"} \cup
                             (IF state.toasts = <<>> THEN {}
                              ELSE {"enter", "leave", "press", "hotkey", "blur", "escape"})))
    ELSE Output(<<>>,
                <<LayoutEffect("layout", <<state.mounted, props.ver, props.id>>),   \* :171
                  PassiveEffect("mount", <<>>),                                    \* :155
                  PassiveEffect("height", <<props.id>>),                           \* :160
                  PassiveEffect("timer", <<props.expanded, props.interacting,
                                           props.obj>>),                           \* :203
                  PassiveEffect("delete", <<props.obj, props.del>>)>>,             \* :243
                IF CloseButton /\ state.mounted THEN {"close"} ELSE {})

Hooks(type, props) ==
    IF type = "Toaster"
    THEN [toasts |-> <<>>, heights |-> {}, expanded |-> FALSE, interacting |-> FALSE]
    ELSE [mounted |-> FALSE, removed |-> FALSE]

\* A publication reaches the subscriber: its setTimeout(0).
Publish(w, i, n) ==
    IF w.subs = 0 THEN [world |-> w, tasks |-> <<>>]
    ELSE [world |-> [w EXCEPT !.pubq = Append(@, <<i, n>>)],
          tasks |-> <<Task("pub", 0)>>]

\* ToastState.dismiss(id), from `w`: the pending rAF is replaced.
Dismiss(w, i) ==
    LET t == IF w.pend[i] = 1 THEN 2 ELSE 1     \* a token for the new frame callback
    IN [world |-> [w EXCEPT !.dism[i] = TRUE, !.pend[i] = t],
        tasks |-> <<Task("srAF", <<i, t>>)>>]

\* Toast.deleteToast(): setRemoved, setHeights, the exit timeout.
DeleteToast(w, ctx) ==
    Result(w,
           <<Set(ctx.self, "removed", TRUE), Update(w.tz, "heights", "hDel", ctx.props.id)>>,
           <<Task("exit", <<ctx.props.id>>)>>)

\* Tasks of the store and of its subscriber. Whoever started one owns it, the Toaster
\* or a Toast (the exit timeout calls dismiss), so both Acts pass them here.
StoreTask(action, w) ==
    LET early == (FramesWait /\ w.pubq # <<>>)
    IN CASE action[2] = "pub" ->
              \* the setTimeout of a subscriber: setToasts(upsert) in flushSync (:678)
              LET h == Head(w.pubq)
              IN Result([w EXCEPT !.pubq = Tail(@), !.fired = ~@,
                                  !.tv[h[1]] = IF @ = 0 THEN 1 ELSE @],
                        <<Update(w.tz, "toasts", "upsert", [id |-> h[1], ver |-> h[2]])>>,
                        <<>>)
      [] action[2] = "srAF" ->
              \* the store's requestAnimationFrame (state.ts:161): tells the subscribers
              LET i == action[3][1]
                  e == [w EXCEPT !.fired = ~@, !.early = @ \/ early]
              IN IF w.pend[i] # action[3][2] THEN Nothing(e)     \* cancelled
                 ELSE IF w.subs = 0 THEN Nothing([e EXCEPT !.pend[i] = 0])
                 ELSE IF FrameGap
                      THEN Result([e EXCEPT !.pend[i] = 0], <<>>, <<Task("draf", <<i>>)>>)
                      ELSE Result([e EXCEPT !.pend[i] = 0, !.tv[i] = IF @ = 0 THEN 0 ELSE 2],
                                  <<Update(w.tz, "toasts", "markDel", [id |-> i])>>, <<>>)
      [] action[2] = "draf" ->
              \* the Toaster's own requestAnimationFrame: setToasts(map delete: true) (:671)
              LET i == action[3][1]
              IN Result([w EXCEPT !.fired = ~@, !.tv[i] = IF @ = 0 THEN 0 ELSE 2,
                                  !.early = @ \/ early],
                        <<Update(w.tz, "toasts", "markDel", [id |-> i])>>, <<>>)

ToasterAct(action, ctx, w) ==
    LET n == w.ops + 1
    IN CASE action[1] = "task" -> StoreTask(action, w)
         [] action[1] = "event" /\ action[2] \in {"create1", "create2"} ->
              \* ToastState.create (state.ts:82): cancels a pending dismissal, drops a
              \* dismissed toast, then updates or adds; publishes either way.
              LET i == IF action[2] = "create1" THEN 1 ELSE 2
                  w1 == [w EXCEPT !.ops = n, !.pend[i] = 0, !.dism[i] = FALSE,
                                  !.st[i] = n, !.lastOp[i] = "create", !.lastVer[i] = n,
                                  !.closed[i] = FALSE]
                  p == Publish(w1, i, n)
              IN IF w.ops >= MaxOps THEN Nothing(w) ELSE Result(p.world, <<>>, p.tasks)
         [] action[1] = "event" /\ action[2] \in {"dismiss1", "dismiss2"} ->
              \* ToastState.dismiss(id) (state.ts:142): a new rAF in place of any pending one.
              LET i == IF action[2] = "dismiss1" THEN 1 ELSE 2
                  d == Dismiss([w EXCEPT !.ops = n, !.lastOp[i] = "dismiss"], i)
              IN IF w.ops >= MaxOps THEN Nothing(w) ELSE Result(d.world, <<>>, d.tasks)
         [] action = <<"event", "dismissAll">> ->
              \* ToastState.dismiss() (state.ts:143): every active toast, handed to the
              \* subscribers at once; nothing is pending in the store.
              LET a == Active(w)
                  w1 == [w EXCEPT !.ops = n,
                                  !.dism = [i \in Ids |-> IF i \in a THEN TRUE ELSE w.dism[i]],
                                  !.lastOp = [i \in Ids |-> IF i \in a THEN "dismiss" ELSE w.lastOp[i]]]
              IN IF w.ops >= MaxOps \/ a = {} THEN Nothing(w)
                 ELSE Result(w1, <<>>,
                             IF w.subs = 0 THEN <<>>
                             ELSE [k \in 1..Cardinality(a) |->
                                     Task("draf", <<CHOOSE i \in a :
                                                      Cardinality({j \in a : j < i}) = k - 1>>)])
         [] action = <<"event", "enter">> ->      \* onMouseEnter / onMouseMove (:841)
              Result([w EXCEPT !.hover = TRUE], <<Set(ctx.self, "expanded", TRUE)>>, <<>>)
         [] action = <<"event", "leave">> ->      \* onMouseLeave (:843)
              Result([w EXCEPT !.hover = FALSE],
                     IF ctx.state.interacting THEN <<>> ELSE <<Set(ctx.self, "expanded", FALSE)>>,
                     <<>>)
         [] action = <<"event", "press">> ->      \* onPointerDown (:850)
              Result([w EXCEPT !.held = TRUE], <<Set(ctx.self, "interacting", TRUE)>>, <<>>)
         [] action = <<"event", "release">> ->    \* onPointerUp (:857): the <ol> hears it
              Result([w EXCEPT !.held = FALSE],
                     IF ctx.state.toasts = <<>> THEN <<>>
                     ELSE <<Set(ctx.self, "interacting", FALSE)>>, <<>>)
         [] action = <<"event", "hotkey">> ->     \* keydown, hotkey (:756)
              Result([w EXCEPT !.focus = TRUE], <<Set(ctx.self, "expanded", TRUE)>>, <<>>)
         [] action = <<"event", "blur">> ->       \* focus leaves; onBlur only gives focus back
              Nothing([w EXCEPT !.focus = FALSE])
         [] action = <<"event", "escape">> ->     \* keydown Escape inside the list (:760-764)
              IF w.focus THEN Result([w EXCEPT !.focus = FALSE],
                                     <<Set(ctx.self, "expanded", FALSE)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"setup", "subscribe">> ->
              \* ToastState.subscribe (state.ts:42): replays the active toasts.
              LET a == Active(w)
                  ids == [k \in 1..Cardinality(a) |->
                            CHOOSE i \in a : Cardinality({j \in a : j < i}) = k - 1]
                  w1 == [w EXCEPT !.subs = @ + 1, !.tz = ctx.self,
                                  !.pubq = @ \o [k \in DOMAIN ids |-> <<ids[k], w.st[ids[k]]>>]]
              IN Result(w1, <<>>, [k \in DOMAIN ids |-> Task("pub", 0)])
         [] action = <<"cleanup", "subscribe">> ->
              Nothing([w EXCEPT !.subs = @ - 1])
         [] action = <<"setup", "collapse">> ->
              IF Len(ctx.state.toasts) <= 1 THEN Result(w, <<Set(ctx.self, "expanded", FALSE)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"cleanup", "collapse">> -> Nothing(w)

ToastAct(action, ctx, w) ==
    LET i == ctx.props.id
        paused == ctx.props.expanded \/ ctx.props.interacting
    IN CASE action[1] = "task" /\ action[2] \in {"pub", "srAF", "draf"} -> StoreTask(action, w)
         [] action = <<"event", "close">> ->           \* close button (:434)
              DeleteToast([w EXCEPT !.closed[i] = TRUE], ctx)
         [] action = <<"setup", "mount">> ->
              Result(w, <<Set(ctx.self, "mounted", TRUE)>>, <<>>)
         [] action = <<"cleanup", "mount">> -> Nothing(w)
         [] action = <<"setup", "height">> ->
              Result(w, <<Update(w.tz, "heights", "hAdd", i)>>, <<>>)
         [] action = <<"cleanup", "height">> ->
              Result(w, <<Update(w.tz, "heights", "hDel", i)>>, <<>>)
         [] action = <<"setup", "layout">> ->           \* adds the height if it is missing
              IF ctx.state.mounted THEN Result(w, <<Update(w.tz, "heights", "hAdd", i)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"cleanup", "layout">> -> Nothing(w)
         [] action = <<"setup", "timer">> ->
              IF ~Finite(i) \/ paused THEN Nothing(w)
              ELSE Result([w EXCEPT !.tm[i] = TRUE], <<>>, <<Task("auto", 0)>>)
         [] action = <<"cleanup", "timer">> ->           \* clearTimeout(timeoutId)
              IF ~w.tm[i] THEN Nothing(w)
              ELSE Cancel(Nothing([w EXCEPT !.tm[i] = FALSE]), {Task("auto", 0)})
         [] action = <<"setup", "delete">> ->
              IF ctx.props.del THEN DeleteToast(w, ctx) ELSE Nothing(w)
         [] action = <<"cleanup", "delete">> -> Nothing(w)
         [] action[1] = "task" /\ action[2] = "auto" ->
              \* the timer fires: onAutoClose, deleteToast()
              DeleteToast([w EXCEPT !.tm[i] = FALSE, !.closed[i] = TRUE, !.fired = ~@], ctx)
         [] action[1] = "task" /\ action[2] = "exit" ->
              \* removeToast(toast) (:657): the updater dismisses an id whose entry has no
              \* delete flag, then removes it from the list.
              LET w1 == [w EXCEPT !.tv[i] = 0, !.fired = ~@]
                  d == Dismiss(w1, i)
              IN IF w.tv[i] = 2 THEN Result(w1, <<Update(w.tz, "toasts", "remove", i)>>, <<>>)
                 ELSE Result(d.world, <<Update(w.tz, "toasts", "remove", i)>>, d.tasks)

Act(type, action, ctx, w) ==
    IF type = "Toaster" THEN ToasterAct(action, ctx, w) ELSE ToastAct(action, ctx, w)

----------------------------------------------------------------------------
\* Instances and what they hold.
Toasters == Instances("Toaster")
Toasts == Instances("Toast")
ToastOf(i) == {p \in Toasts : PropsOf(p).id = i}
Shown(i) == \E p \in ToastOf(i) : ~PropsOf(p).del /\ ~StateOf(p).removed

\* Nothing of the store's or of the Toaster's own is waiting.
Settled ==
    Quiescent /\ \A n \in DOMAIN tasks : tasks[n].name \notin {"pub", "srAF", "draf", "exit"}

\* The last thing the app did with an id wins: after toast() it is on screen
\* (unless it auto-closed since), with the text of that call; after dismiss() it
\* is not.
LastCallWins ==
    Settled =>
        \A i \in Ids :
            /\ ((world.lastOp[i] = "create" /\ ~world.closed[i]) =>
                  (Shown(i) /\ \A p \in ToastOf(i) : PropsOf(p).ver = world.lastVer[i]))
            /\ (world.lastOp[i] = "dismiss" => ~Shown(i))

\* What toast.getToasts() reports is what is on screen.
StoreMatchesScreen ==
    Settled =>
        \A i \in Ids : (i \in Active(world)) = Shown(i)

\* No toast is left stuck in the list as "deleting" for ever, and a toast that was
\* removed does not stay in the heights.
HeightsMatchToasts ==
    Settled =>
        \A i \in Ids : (\E p \in Toasters : i \in StateOf(p).heights) =
                          (\E p \in ToastOf(i) : ~StateOf(p).removed /\ StateOf(p).mounted)

\* While a toast leaves, it has given up its place in the stack.
ExitingGivesUpItsHeight ==
    Quiescent =>
        \A p \in Toasts :
            (StateOf(p).removed =>
                \A q \in Toasters : PropsOf(p).id \notin StateOf(q).heights)

\* When nobody hovers, focuses or holds the list, a toast with a duration has a timer.
TimerRunsWhenIdle ==
    (Quiescent /\ ~world.hover /\ ~world.focus /\ ~world.held) =>
        \A p \in Toasts :
            ((Finite(PropsOf(p).id) /\ ~StateOf(p).removed /\ ~PropsOf(p).del) =>
                \E n \in DOMAIN tasks : tasks[n].name = "auto")

\* With no pointer over the toasts and no focus in them, the stack is not held open.
\* While it is, no toast's timer runs.
NotHeldOpenByNobody ==
    (Quiescent /\ ~world.hover /\ ~world.focus) =>
        \A p \in Toasters : ~StateOf(p).expanded

\* After the pointer is released, the stack is not still "interacting".
NotInteractingAfterRelease ==
    (Quiescent /\ ~world.held) =>
        \A p \in Toasters : ~StateOf(p).interacting

Small == Bounded(MaxMounts, MaxTasks) /\ ~world.early

\* A timer or a frame callback is a task of its own: React has finished the render
\* and the effects of the step before it (flushSync does so for a publication; the
\* others are 16 ms or more away).
TasksWait == world'.fired # world.fired => Quiescent

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state, tree[p].el.props>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world,
     log |-> log]
=============================================================================

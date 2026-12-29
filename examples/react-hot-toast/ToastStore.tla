---------------------------- MODULE ToastStore -----------------------------
(***************************************************************************)
(* A model of react-hot-toast 2.6.1 at commit e725d38: the store of        *)
(* core/store.ts, the toast() calls of core/toast.ts, and the hooks        *)
(* useStore and useToaster, which <Toaster> uses.                          *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS
    Headless,  \* TRUE: a renderer built on useToaster(), with no height ref
    Fix        \* the proposed fixes that are on: {} is the library as it is

MaxTime == 3
\* Durations in ticks of the model's clock.
Forever == 99
Duration(t) == IF t.duration # 0 THEN t.duration
               ELSE IF t.type = "loading" THEN Forever ELSE 2

\* What memoryState holds for a toaster that was never dispatched to.
Missing == [defined |-> FALSE, tid |-> "", v |-> 0, toasts |-> <<>>, pausedAt |-> 0]
Empty(tid) == [Missing EXCEPT !.defined = TRUE, !.tid = tid]
\* setState(undefined): the next render reads state.toasts and throws.
\* (tid, v) stands for the identity of the object, which the library compares
\* with !==: every dispatch makes a new one.
Undefined == [Missing EXCEPT !.pausedAt = -1]

Memory(w, tid) == IF tid \in DOMAIN w.store THEN w.store[tid] ELSE Missing

----------------------------------------------------------------------------
(* The reducer. A toast is [id, type, visible, dismissed, created,         *)
(* paused, icon, duration]; icon "" and duration 0 are options not given.  *)

Has(s, id) == \E i \in DOMAIN s.toasts : s.toasts[i].id = id

Merge(old, new) ==
    [new EXCEPT !.icon = IF @ = "" THEN old.icon ELSE @,
                !.duration = IF @ = 0 THEN old.duration ELSE @]

Reducer(s, a) ==
    CASE a.type = "upsert" ->
           [s EXCEPT !.toasts =
               IF Has(s, a.toast.id)
               THEN [i \in DOMAIN @ |->
                        IF @[i].id = a.toast.id THEN Merge(@[i], a.toast) ELSE @[i]]
               ELSE <<a.toast>> \o @]
      [] a.type = "dismiss" ->
           [s EXCEPT !.toasts =
               [i \in DOMAIN @ |->
                   IF a.id = "" \/ @[i].id = a.id
                   THEN [@[i] EXCEPT !.visible = FALSE, !.dismissed = TRUE]
                   ELSE @[i]]]
      [] a.type = "remove" ->
           [s EXCEPT !.toasts = SelectSeq(@, LAMBDA t : a.id # "" /\ t.id # a.id)]
      [] a.type = "update" -> s     \* the height of one toast: a new object
      [] a.type = "startPause" -> [s EXCEPT !.pausedAt = a.time]
      [] a.type = "endPause" ->
           [s EXCEPT !.pausedAt = 0,
                     !.toasts = [i \in DOMAIN @ |->
                         LET from == IF "pause" \in Fix /\ @[i].created > s.pausedAt
                                     THEN @[i].created ELSE s.pausedAt
                         IN [@[i] EXCEPT !.paused = @ + (a.time - from)]]]

----------------------------------------------------------------------------
(* What a handler or an effect has done so far: the world, the setState    *)
(* calls on subscribers, and the timers it started.                        *)

Acc(self, w) == [self |-> self, w |-> w, ups |-> <<>>, tasks |-> <<>>, cancel |-> {}]
Done(a) == Cancel(Result(a.w, a.ups, a.tasks), a.cancel)

RECURSIVE Tell(_, _, _)
Tell(listeners, tid, state) ==
    IF listeners = <<>> THEN <<>>
    ELSE LET l == Head(listeners)
         IN (IF l.tid = tid THEN <<Set(l.self, "snap", state)>> ELSE <<>>)
            \o Tell(Tail(listeners), tid, state)

\* dispatch(action, toasterId)
Send(a, tid, action) ==
    LET old == IF tid \in DOMAIN a.w.store THEN a.w.store[tid] ELSE Empty(tid)
        new == [Reducer(old, action) EXCEPT !.v = old.v + 1]
    IN [a EXCEPT !.w.store = (tid :> new) @@ @,
                 !.ups = @ \o Tell(a.w.listeners, tid, new)]

RECURSIVE SendEach(_, _, _)
SendEach(a, tids, action) ==
    IF tids = {} THEN a
    ELSE LET tid == CHOOSE t \in tids : TRUE
         IN SendEach(Send(a, tid, action), tids \ {tid}, action)

\* toast.dismiss(id, toasterId); tid "" is no toasterId.
Dismiss(a, id, tid) ==
    IF tid # "" THEN Send(a, tid, [type |-> "dismiss", id |-> id])
    ELSE SendEach(a, DOMAIN a.w.store, [type |-> "dismiss", id |-> id])

\* toast(), toast.loading(), toast.success(): createToast and an upsert.
Show(a, id, type, tid, icon, duration) ==
    LET owners == {t \in DOMAIN a.w.store : Has(a.w.store[t], id)}
        to == IF tid # "" THEN tid
              ELSE IF owners # {} THEN CHOOSE t \in owners : TRUE ELSE "default"
        toast == [id |-> id, type |-> type, visible |-> TRUE, dismissed |-> FALSE,
                  created |-> a.w.now, paused |-> 0, icon |-> icon,
                  duration |-> duration]
        \* An upsert starts createdAt and pauseDuration again.
        b == [a EXCEPT !.w.hovered = (id :> 0) @@ @]
    IN Send(b, to, [type |-> "upsert", toast |-> toast])

----------------------------------------------------------------------------
(* <Toaster toasterId={tid}>. props.boot stands for what memoryState held  *)
(* at the first render: InitState cannot read the world.                   *)

ToasterState(props) ==
    [snap |-> IF props.boot.defined THEN props.boot ELSE Missing,
     initial |-> props.boot,
     \* useCallback(addToRemoveQueue, []) keeps the first render's dispatch.
     firstId |-> props.tid]

(* events: <<"enter", "leave">> are the pointer, for the scenarios that use it. *)
ToasterView(props, state, w, events) ==
    IF state.snap = Undefined THEN Throw
    ELSE Output(IF Headless THEN <<>>
                ELSE [i \in DOMAIN state.snap.toasts |->
                         LET id == state.snap.toasts[i].id
                         IN KeyedElement("Wrapper", id,
                                         [id |-> id, tid |-> props.tid])],
                <<PassiveEffect("subscribe", <<props.tid>>),
                  \* mergedToasts is a new array in every render.
                  EveryRender(PassiveEffect("timers", <<>>)),
                  EveryRender(PassiveEffect("queue", <<>>)),
                  PassiveEffect("unmount", <<>>)>>,
                events)

(* <ToastWrapper>: its ref callback measures the toast. It is attached again *)
(* when onHeightUpdate changes, which is when toasterId does.              *)
WrapperView(props) ==
    Output(<<>>, <<LayoutEffect("height", <<props.tid>>)>>, {})

WrapperDo(action, ctx, w) ==
    IF action = <<"setup", "height">>
    THEN Done(Send(Acc(ctx.self, w), ctx.props.tid,
                   [type |-> "update", id |-> ctx.props.id]))
    ELSE Nothing(w)

Refs(ctx, name) == ReadRef(ctx, name, {})

Range(s) == {s[i] : i \in DOMAIN s}

\* The effect that starts a timer for each toast.
RECURSIVE Start(_, _, _, _)
Start(a, toasts, tid, started) ==
    IF toasts = <<>> THEN [a |-> a, started |-> started]
    ELSE LET t == Head(toasts)
             left == Duration(t) + t.paused - (a.w.now - t.created)
             arg == [id |-> t.id, tid |-> tid, due |-> a.w.now + left]
         IN IF Duration(t) = Forever THEN Start(a, Tail(toasts), tid, started)
            \* The clock is coarse: a 0 ms timer for a hidden toast would fire
            \* again and again, where a real clock moves on by then.
            ELSE IF left < 0 \/ (left = 0 /\ ~t.visible)
            THEN Start(IF t.visible THEN Dismiss(a, t.id, "") ELSE a,
                       Tail(toasts), tid, started)
            ELSE Start([a EXCEPT !.tasks = Append(@, Task("expire", arg))],
                       Tail(toasts), tid, started \cup {arg})

\* The effect that queues dismissed toasts for removal.
RECURSIVE Queue_(_, _, _, _)
Queue_(a, toasts, tid, queued) ==
    IF toasts = <<>> THEN [a |-> a, queued |-> queued]
    ELSE LET t == Head(toasts)
             mine == {q \in queued : q.id = t.id}
             arg == [id |-> t.id, tid |-> tid, due |-> a.w.now + 1]
         IN IF t.dismissed
            THEN IF mine # {} THEN Queue_(a, Tail(toasts), tid, queued)
                 ELSE Queue_([a EXCEPT !.tasks = Append(@, Task("remove", arg))],
                             Tail(toasts), tid, queued \cup {arg})
            ELSE Queue_([a EXCEPT !.cancel = @ \cup {Task("remove", q) : q \in mine}],
                        Tail(toasts), tid, queued \ mine)

ToasterDo(action, ctx, w) ==
    LET self == ctx.self
        tid == ctx.props.tid
        state == ctx.state
        a == Acc(self, w)
        mem == Memory(w, tid)
    IN CASE action = <<"setup", "subscribe">> ->
              LET b == [a EXCEPT !.w.listeners = Append(@, [self |-> self, tid |-> tid])]
                  Same(x) == <<x.tid, x.v>> = <<mem.tid, mem.v>>
                  \* The fix sets the state every time: an older update may
                  \* still be queued, so what was rendered proves nothing.
                  sync == IF "snapshot" \in Fix
                          THEN <<Set(self, "snap", mem)>>
                          ELSE IF Same(state.initial) THEN <<>>
                          ELSE <<Set(self, "snap",
                                     IF mem.defined THEN mem ELSE Undefined)>>
              IN Done([b EXCEPT !.ups = sync])
         [] action = <<"cleanup", "subscribe">> ->
              Done([a EXCEPT !.w.listeners =
                       SelectSeq(@, LAMBDA l : ~(l.self = self /\ l.tid = tid))])
         [] action = <<"setup", "timers">> ->
              IF state.snap.pausedAt # 0 THEN Done(a)
              ELSE LET r == Start(a, state.snap.toasts, tid, {})
                   IN Done([r.a EXCEPT !.ups = @ \o <<SetRef(self, "timers", r.started)>>])
         [] action = <<"cleanup", "timers">> ->
              Done([a EXCEPT !.cancel = {Task("expire", x) : x \in Refs(ctx, "timers")},
                             !.ups = <<SetRef(self, "timers", {})>>])
         [] action = <<"setup", "queue">> ->
              LET to == IF "dispatch" \in Fix THEN tid ELSE state.firstId
                  r == Queue_(a, state.snap.toasts, to, Refs(ctx, "queue"))
              IN Done([r.a EXCEPT !.ups = @ \o <<SetRef(self, "queue", r.queued)>>])
         [] action = <<"cleanup", "queue">> -> Done(a)
         [] action = <<"setup", "unmount">> -> Done(a)
         [] action = <<"cleanup", "unmount">> ->
              IF "clear" \notin Fix THEN Done(a)
              ELSE Done([a EXCEPT
                       !.cancel = {Task("remove", q) : q \in Refs(ctx, "queue")},
                       !.ups = <<SetRef(self, "queue", {})>>])
         [] action = <<"event", "enter">> ->
              Done(Send(a, tid, [type |-> "startPause", time |-> w.now]))
         [] action = <<"event", "leave">> ->
              IF state.snap.pausedAt = 0 THEN Done(a)
              ELSE Done(Send(a, tid, [type |-> "endPause", time |-> w.now]))
         [] action[1] = "task" /\ action[2] = "expire" ->
              IF w.now < action[3].due
              THEN Done([a EXCEPT !.tasks = <<Task("expire", action[3])>>])
              ELSE Done(Dismiss(a, action[3].id, action[3].tid))
         [] action[1] = "task" /\ action[2] = "remove" ->
              IF w.now < action[3].due
              THEN Done([a EXCEPT !.tasks = <<Task("remove", action[3])>>])
              ELSE LET shown == LET s == Memory(w, action[3].tid)
                                IN \E i \in DOMAIN s.toasts :
                                      s.toasts[i].id = action[3].id /\ s.toasts[i].visible
                       keep == "recheck" \in Fix /\ shown
                       b == [a EXCEPT !.w.removedVisible = @ \/ (shown /\ ~keep),
                                      !.ups = <<SetRef(self, "queue",
                                          {q \in Refs(ctx, "queue") : q.id # action[3].id})>>]
                   IN Done(IF keep THEN b
                           ELSE Send(b, action[3].tid,
                                     [type |-> "remove", id |-> action[3].id]))

----------------------------------------------------------------------------
(* The world, and the clock. Each scenario bounds its clicks itself.       *)

World0 ==
    [store |-> [x \in {} |-> Missing], listeners |-> <<>>, now |-> 1,
     hovered |-> [x \in {} |-> 0], removedVisible |-> FALSE, clicks |-> 0,
     over |-> FALSE]     \* the pointer is over the toasts

\* A tick: hovered counts, for each toast, the ticks it was paused.
Tick(w) ==
    IF w.now >= MaxTime THEN {}
    ELSE {Nothing([w EXCEPT !.now = @ + 1,
              !.hovered = [id \in DOMAIN @ |->
                  IF \E t \in DOMAIN w.store :
                        w.store[t].pausedAt # 0 /\ Has(w.store[t], id)
                  THEN @[id] + 1 ELSE @[id]]])}

Toasters == Instances("Toaster")
Settled == Quiescent /\ tasks = <<>>
=============================================================================

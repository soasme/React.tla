-------------------------- MODULE UseIntervalTimeout --------------------------
(***************************************************************************)
(* useInterval and useTimeout of usehooks-ts 3.1.1 (src/useInterval/        *)
(* useInterval.ts, src/useTimeout/useTimeout.ts) in one component under a   *)
(* parent that can unmount it:                                              *)
(*                                                                          *)
(*   useInterval(onTick, tickDelay);  useTimeout(onAlarm, alarmDelay);      *)
(*                                                                          *)
(* Each hook is, in the order of its lines:                                 *)
(*   const saved = useRef(callback)                                         *)
(*   useIsomorphicLayoutEffect(() => { saved.current = callback },          *)
(*                             [callback])             // "save..."        *)
(*   useEffect(() => {                                       // "interval"  *)
(*     if (delay === null) return;   // useTimeout: !delay && delay !== 0   *)
(*     const id = setInterval(() => saved.current(), delay)   // setTimeout  *)
(*     return () => clearInterval(id)                         // clearTimeout*)
(*   }, [delay])                                                            *)
(*                                                                          *)
(* A delay of 0 in the model is `null`; 1 and 2 are two real delays. The    *)
(* callback's version is `cb` (a render with a new inline callback), and    *)
(* `saved` in the world is saved.current. A timer is the task "tick" or     *)
(* "alarm", numbered by the run of the effect that made it; an interval     *)
(* starts the next tick when it fires. The hooks have no fix to model.      *)
(*                                                                          *)
(* Not modelled: the length of a delay, a callback that throws, the delay   *)
(* of 0 that real timers clamp, timers of a different tab.                  *)
(***************************************************************************)
EXTENDS React, FiniteSets

App == Element("Page", NoProps)

World == [live |-> 0, ever |-> FALSE,    \* the mount effect, as in a useUnmount
          run |-> 0,                     \* effect runs so far
          tickId |-> 0, alarmId |-> 0,   \* the run that owns each live timer
          savedTick |-> 0, savedAlarm |-> 0,   \* the two saved.current
          ticks |-> 0, ticksAfterUnmount |-> 0,
          alarms |-> [d \in 1..2 |-> 0], alarmsAfterUnmount |-> 0,
          changes |-> 0]

View(type, props, state, w) ==
    IF type = "Page"
    THEN Output(<<IF state.open THEN Element("Timers", NoProps) ELSE Hole>>,
                <<>>, {"close"})
    ELSE Output(<<>>,
                <<PassiveEffect("mount", <<>>),
                  LayoutEffect("saveTick", <<state.cb>>),
                  PassiveEffect("interval", <<state.tickDelay>>),
                  LayoutEffect("saveAlarm", <<state.cb>>),
                  PassiveEffect("timeout", <<state.alarmDelay>>)>>,
                {"newCb", "tickDelay", "alarmDelay"})

Hooks(type, props) ==
    IF type = "Page" THEN [open |-> TRUE]
    ELSE [cb |-> 1, tickDelay |-> 1, alarmDelay |-> 1]

Act(type, action, ctx, w) ==
    LET s == ctx.state
        run == w.run + 1
        started == [w EXCEPT !.run = run]
    IN CASE action = <<"event", "close">> ->
              Result(w, <<Set(ctx.self, "open", FALSE)>>, <<>>)
         [] action = <<"setup", "mount">> ->
              Nothing([w EXCEPT !.live = @ + 1, !.ever = TRUE])
         [] action = <<"cleanup", "mount">> -> Nothing([w EXCEPT !.live = @ - 1])
         \* the two callbacks change and the two delays change
         [] action = <<"event", "newCb">> ->
              IF s.cb < 2 THEN Result(w, <<Set(ctx.self, "cb", s.cb + 1)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"event", "tickDelay">> ->
              IF w.changes < 2
              THEN Result([w EXCEPT !.changes = @ + 1],
                          <<Set(ctx.self, "tickDelay", (s.tickDelay + 1) % 3)>>, <<>>)
              ELSE Nothing(w)
         [] action = <<"event", "alarmDelay">> ->
              IF w.changes < 2
              THEN Result([w EXCEPT !.changes = @ + 1],
                          <<Set(ctx.self, "alarmDelay", (s.alarmDelay + 1) % 3)>>, <<>>)
              ELSE Nothing(w)
         \* saved.current = callback
         [] action = <<"setup", "saveTick">> -> Nothing([w EXCEPT !.savedTick = s.cb])
         [] action = <<"cleanup", "saveTick">> -> Nothing(w)
         [] action = <<"setup", "saveAlarm">> -> Nothing([w EXCEPT !.savedAlarm = s.cb])
         [] action = <<"cleanup", "saveAlarm">> -> Nothing(w)
         \* setInterval(...) / clearInterval(id)
         [] action = <<"setup", "interval">> ->
              IF s.tickDelay = 0 THEN Nothing(w)
              ELSE Result([started EXCEPT !.tickId = run], <<>>, <<Task("tick", run)>>)
         [] action = <<"cleanup", "interval">> ->
              IF s.tickDelay = 0 THEN Nothing(w)
              ELSE Cancel(Nothing([w EXCEPT !.tickId = 0]), {Task("tick", w.tickId)})
         \* setTimeout(...) / clearTimeout(id)
         [] action = <<"setup", "timeout">> ->
              IF s.alarmDelay = 0 THEN Nothing(w)
              ELSE Result([started EXCEPT !.alarmId = run], <<>>, <<Task("alarm", run)>>)
         [] action = <<"cleanup", "timeout">> ->
              IF s.alarmDelay = 0 THEN Nothing(w)
              ELSE Cancel(Nothing([w EXCEPT !.alarmId = 0]), {Task("alarm", w.alarmId)})
         \* the timers fire: saved.current() runs
         [] action[1] = "task" /\ action[2] = "tick" ->
              Result([w EXCEPT !.ticks = IF @ < 2 THEN @ + 1 ELSE @,    \* saturates
                                    !.ticksAfterUnmount = IF w.ever /\ w.live = 0 THEN 1 ELSE @],
                          <<>>, <<Task("tick", action[3])>>)
         [] action[1] = "task" /\ action[2] = "alarm" ->
              Nothing([w EXCEPT !.alarmId = 0,
                                !.alarms[ctx.state.alarmDelay] = @ + 1,
                                !.alarmsAfterUnmount = IF w.ever /\ w.live = 0 THEN 1 ELSE @])

NoTickAfterUnmount == world.ticksAfterUnmount = 0
NoAlarmAfterUnmount == world.alarmsAfterUnmount = 0

\* At most one interval and one timeout wait at a time, StrictMode included.
OneTimerEach ==
    /\ Cardinality({n \in DOMAIN tasks : tasks[n].name = "tick"}) <= 1
    /\ Cardinality({n \in DOMAIN tasks : tasks[n].name = "alarm"}) <= 1

\* A delay of null stops the interval, and a delay starts it.
IntervalFollowsDelay ==
    Quiescent =>
        \A p \in Instances("Timers") :
            (StateOf(p).tickDelay # 0) =
                (\E n \in DOMAIN tasks : tasks[n].name = "tick")

\* A timeout waits only for a delay that is not null, and a delay that is not
\* null has either a timeout waiting or one that has fired.
TimeoutFollowsDelay ==
    Quiescent =>
        \A p \in Instances("Timers") :
            LET d == StateOf(p).alarmDelay
                waiting == \E n \in DOMAIN tasks : tasks[n].name = "alarm"
            IN IF d = 0 THEN ~waiting ELSE waiting \/ world.alarms[d] > 0

\* What a timer calls is the callback of the latest render.
CallsLatestCallback ==
    Quiescent =>
        \A p \in Instances("Timers") :
            /\ world.savedTick = StateOf(p).cb
            /\ world.savedAlarm = StateOf(p).cb

Small == Bounded(2, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world,
     log |-> log]
=============================================================================

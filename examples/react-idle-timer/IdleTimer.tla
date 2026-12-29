---- MODULE IdleTimer ----
(***************************************************************************)
(* A component that uses useIdleTimer 5.7.3 (the hook's refs are in IdleLib):*)
(*                                                                         *)
(*   function Host({ timeout, debounce }) {                                *)
(*     const [ui, setUi] = useState('active');                             *)
(*     const idleTimer = useIdleTimer({ timeout, promptBeforeIdle, debounce,*)
(*       stopOnIdle, startOnMount,                                         *)
(*       onPrompt: () => setUi('prompt'), onIdle: () => setUi('idle'),     *)
(*       onActive: () => setUi('active'), onAction: log });                *)
(*     return <>                                                           *)
(*       <button onClick={() => idleTimer.pause()}>pause</button>   // and  *)
(*       resume, reset, activate: one button each                          *)
(*     </>;                                                                *)
(*   }                                                                     *)
(*   function App() { // buttons: change timeout, change debounce, unmount *)
(*     return open && <Host timeout={timeout} debounce={debounce} />;      *)
(*   }                                                                     *)
(*                                                                         *)
(* A user's mouse or key press is the handler "activity" of Host. It does   *)
(* nothing when the hook has no listeners bound (h.bound), as the DOM does. *)
(* Each setTimeout is a React.tla Task that cannot finish before it is due; *)
(* time is world.now. world.calls lists each callback the app received.     *)
(* A handler runs only once the passive effects of the last commit have run. *)
(***************************************************************************)
EXTENDS React, IdleLib

CONSTANTS Timeout2, Ops, MaxOps, MaxNow, CanRetime, CanRedebounce, CanUnmount

App == Element("App", NoProps)

World == [now |-> 1, h |-> HInit, calls |-> <<>>, mounted |-> FALSE, ops |-> 0,
          userPaused |-> FALSE, knows |-> FALSE, retimed |-> FALSE, redebounced |-> FALSE, closed |-> FALSE]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Host", [timeout |-> state.timeout, debounce |-> state.debounce])
                  ELSE Hole>>,
                <<>>,
                (IF CanRetime /\ ~w.retimed THEN {"retime"} ELSE {}) \union
                (IF CanRedebounce /\ ~w.redebounced THEN {"redebounce"} ELSE {}) \union
                (IF CanUnmount /\ ~w.closed THEN {"unmount"} ELSE {}))
    ELSE Output(<<>>,
                \* The effects of useIdleTimer, in the order of its source (the ones for refs
                \* of callbacks, sendSyncEvent and the tab manager have nothing to do here).
                <<PassiveEffect("opts", <<props.timeout>>),
                  PassiveEffect("disabled", <<>>),
                  PassiveEffect("handler", <<props.debounce>>),
                  PassiveEffect("mount", <<>>),
                  PassiveEffect("dynStart", <<>>),
                  PassiveEffect("dynEvents", <<>>),
                  PassiveEffect("firstLoad", <<>>)>>,
                (IF w.ops < MaxOps THEN Ops ELSE {}))

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE, timeout |-> Timeout, debounce |-> Debounce0]
    ELSE [ui |-> "active"]

\* What an operator did: the refs, the callbacks (each one that sets the Host's state
\* is a Set), the timers started and given up.
Run(ctx, w, m) ==
    LET w1 == [w EXCEPT !.h = m.h,
                        !.calls = @ \o [i \in 1..Len(m.cb) |-> [cb |-> m.cb[i], mounted |-> w.mounted]]]
        cbui == SelectSeq(m.cb, LAMBDA c : c # "action")
        ups == [i \in 1..Len(cbui) |-> Set(ctx.self, "ui", cbui[i])]
        starts == (IF m.new # 0 THEN <<Task("timer", m.new)>> ELSE <<>>) \o
                  (IF m.dnew # <<>> THEN <<Task("deb", m.dnew)>> ELSE <<>>)
        cancels == {Task("timer", id) : id \in m.clear} \union
                   {Task("deb", x) : x \in m.dclear}
        r == Result(w1, ups, starts)
    IN IF cancels = {} THEN r ELSE Cancel(r, cancels)

Act(type, action, ctx, w) ==
    LET h == w.h
        t == w.now
    IN CASE action[1] = "event" /\ passive # <<>> -> Nothing(w)   \* effects flush before input
         [] action = <<"event", "retime">> ->
              Result([w EXCEPT !.retimed = TRUE], <<Set(ctx.self, "timeout", Timeout2)>>, <<>>)
         [] action = <<"event", "redebounce">> ->
              Result([w EXCEPT !.redebounced = TRUE], <<Set(ctx.self, "debounce", 2)>>, <<>>)
         [] action = <<"event", "unmount">> ->
              Result([w EXCEPT !.closed = TRUE], <<Set(ctx.self, "open", FALSE)>>, <<>>)
         [] action[1] = "event" /\ action[2] \in Ops /\ w.ops >= MaxOps -> Nothing(w)
         \* idleTimer.pause(), ...: a click handler
         [] action = <<"event", "pause">> ->
              Run(ctx, [w EXCEPT !.ops = @ + 1, !.userPaused = ~h.paused \/ @], Pause(M0(h), t))
         [] action = <<"event", "resume">> ->
              Run(ctx, [w EXCEPT !.ops = @ + 1, !.userPaused = FALSE], Resume(M0(h), t))
         [] action = <<"event", "reset">> ->
              Run(ctx, [w EXCEPT !.ops = @ + 1, !.userPaused = FALSE, !.knows = TRUE], Reset(M0(h), t))
         [] action = <<"event", "activate">> ->
              Run(ctx, [w EXCEPT !.ops = @ + 1, !.userPaused = FALSE], Activate(M0(h), t))
         \* a mouse or key press on the document
         [] action = <<"event", "activity">> ->
              IF h.bound THEN Run(ctx, [w EXCEPT !.ops = @ + 1], EventHandler(h, t))
              ELSE Nothing([w EXCEPT !.ops = @ + 1])
         \* useEffect(() => {...}, [timeout, promptBeforeIdle, ...])
         [] action = <<"setup", "opts">> -> Run(ctx, w, OptsEffect(h, t, ctx.props.timeout))
         [] action = <<"cleanup", "opts">> -> Nothing(w)
         \* useEffect(() => {...}, [disabled])
         [] action = <<"setup", "disabled">> -> Run(ctx, w, DisabledEffect(h, t))
         [] action = <<"cleanup", "disabled">> -> Nothing(w)
         \* useEffect(() => { handleEvent.current = ...; }, [eventsThrottle, throttle, debounce, ...])
         [] action = <<"setup", "handler">> -> Run(ctx, w, HandlerEffect(h, ctx.props.debounce))
         [] action = <<"cleanup", "handler">> -> Nothing(w)
         \* useEffect(() => { ...; return () => {...}; }, [])
         [] action = <<"setup", "mount">> -> Nothing([w EXCEPT !.mounted = TRUE])
         [] action = <<"cleanup", "mount">> ->
              Run(ctx, [w EXCEPT !.mounted = FALSE], UnmountCleanup(h, ctx.props.debounce))
         \* useEffect(() => { ...start() or bindEvents() }, [startManually, startOnMount, disabled, firstLoad])
         [] action = <<"setup", "dynStart">> ->
              LET m0 == IF ~h.firstLoad THEN Unbind(Destroy(M0(h)), TRUE) ELSE M0(h)
              IN Run(ctx, w, IF StartOnMount THEN Start(m0, t) ELSE Bind(m0))
         [] action = <<"cleanup", "dynStart">> -> Nothing(w)
         \* useEffect(() => {...}, [element, JSON.stringify(events), ...]): nothing on first load
         [] action = <<"setup", "dynEvents">> ->
              IF h.firstLoad THEN Nothing(w)
              ELSE LET m0 == Unbind(M0(h), FALSE)
                   IN Run(ctx, w, IF StartOnMount THEN Start(m0, t) ELSE Bind(m0))
         [] action = <<"cleanup", "dynEvents">> -> Nothing(w)
         [] action = <<"setup", "firstLoad">> -> Nothing([w EXCEPT !.h.firstLoad = FALSE])
         [] action = <<"cleanup", "firstLoad">> -> Nothing(w)
         \* setTimeout(toggleIdleState, ...): it cannot run before it is due.
         [] action[1] = "task" /\ action[2] = "timer" ->
              IF action[3] # h.tId THEN Nothing(w)
              ELSE IF t < h.due THEN Result(w, <<>>, <<Task("timer", action[3])>>)
              ELSE Run(ctx, w, ToggleIdleState(M0([h EXCEPT !.tId = 0]), t))
         \* the debounced onAction's setTimeout
         [] action[1] = "task" /\ action[2] = "deb" ->
              LET d == action[3][1]
                  n == action[3][2]
              IN IF t < h.debDue[d] THEN Result(w, <<>>, <<Task("deb", action[3])>>)
                 ELSE Run(ctx, w, DebFire(M0(h), d, n))

\* Time passes.
Clock(w) == IF w.now < MaxNow THEN {Nothing([w EXCEPT !.now = @ + 1])} ELSE {}

----------------------------------------------------------------------------
\* After unmount the app is not called back.
NoCallbackAfterUnmount == \A i \in 1..Len(world.calls) : world.calls[i].mounted

\* pause() holds until resume(), start(), reset() or activate(): a prop change does not end it.
PausedStaysPaused == (world.userPaused /\ world.mounted) => world.h.paused

\* The next expiry is at most one phase away: the quiet time, or the prompt's.
TimerWithinPhase ==
    (world.mounted /\ world.h.tId # 0 /\ ~world.h.idle) =>
        world.h.due - world.now <= IF world.h.prompted THEN world.h.promptRef ELSE world.h.timeoutRef

\* When idle, and not stopped on idle, user activity can still be heard.
IdleCanWake ==
    (world.mounted /\ world.h.idle /\ ~StopOnIdle /\ ~world.h.paused) => world.h.bound

\* Idle time is a part of the time since mount.
IdleTimeSane == world.h.totalIdle <= world.now - world.h.startTime

\* The hook is not prompted while idle.
NotPromptedWhenIdle == ~(world.h.idle /\ world.h.prompted)

\* What the app was told matches the hook, until the app calls reset() itself (reset() and
\* start() do not call back, by design).
UiMatchesHook ==
    (Quiescent /\ world.mounted /\ ~world.knows) =>
        \A p \in Instances("Host") :
            StateOf(p).ui = IF world.h.idle THEN "idle" ELSE IF world.h.prompted THEN "prompt" ELSE "active"

Small == Bounded(2, 3) /\ world.now <= MaxNow

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     h |-> [k \in {"idle", "prompted", "paused", "bound", "tId", "due", "timeoutRef", "lastActive",
                   "totalIdle", "remaining", "debN"} |-> world.h[k]],
     now |-> world.now, calls |-> world.calls, userPaused |-> world.userPaused]
====

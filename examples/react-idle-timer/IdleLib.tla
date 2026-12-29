---- MODULE IdleLib ----
(***************************************************************************)
(* react-idle-timer 5.7.3, useIdleTimer, as operators on the hook's refs.  *)
(*                                                                         *)
(* Source: https://github.com/SupremeTechnopriest/react-idle-timer/blob/51bd8cbed842b151dfbbeb96af047ac5a6fc9b7b/src/useIdleTimer.tsx *)
(* Each operator names the function of that file it follows.               *)
(*                                                                         *)
(* `h` is the record of the hook's refs (all of them are useRef, so the     *)
(* functions of the hook are not stale: they read h as it is now).         *)
(* Time is the number `t`. 0 stands for null in lastActive, lastIdle, tId.  *)
(* An operator returns m: the new refs `h`, the callbacks it called `cb`    *)
(* in order, the timers to give up `clear`, the timer it started `new`,     *)
(* and the debounced onAction timer it started `dnew` and gave up `dclear`.  *)
(***************************************************************************)
EXTENDS Naturals, Sequences, FiniteSets

CONSTANTS Timeout, PromptBefore, StopOnIdle, StartOnMount, Debounce0, DebWait
CONSTANT Fixed   \* TRUE: the fixes suggested in docs/bugs-found/react-idle-timer.md
CONSTANT FixPhase \* TRUE: only the fix of bug 1 (pause() keeps the time to the prompt), so that bug 8 shows
DebIds == {1, 2}  \* a debounced onAction is told apart by its `debounce` value

HInit == [idle |-> FALSE, prompted |-> FALSE, paused |-> FALSE, firstLoad |-> TRUE,
          bound |-> FALSE, tId |-> 0, due |-> 0, seq |-> 0,
          lastActive |-> 0, lastIdle |-> 0, lastReset |-> 1, startTime |-> 1,
          idleTime |-> 0, totalIdle |-> 0, promptTime |-> 0, remaining |-> 0,
          timeoutRef |-> Timeout, promptRef |-> 0,
          hDeb |-> Debounce0,            \* the debounce value of the handleEvent in use
          debN |-> [d \in DebIds |-> 0], \* pending debounced onAction: its number or 0
          debDue |-> [d \in DebIds |-> 0], debSeq |-> 0]

M0(h) == [h |-> h, cb |-> <<>>, clear |-> {}, new |-> 0, dnew |-> <<>>, dclear |-> {}]

Say(m, c) == [m EXCEPT !.cb = Append(@, c)]
Max0(x) == IF x < 0 THEN 0 ELSE x

\* destroyTimeout()
Destroy(m) ==
    IF m.h.tId = 0 THEN m
    ELSE IF m.new = m.h.tId THEN [m EXCEPT !.new = 0, !.h.tId = 0]
    ELSE [m EXCEPT !.clear = @ \union {m.h.tId}, !.h.tId = 0]

\* createTimeout(time, setLastActive)
Create(m, t, time, setLast) ==
    LET m1 == Destroy(m)
        id == m1.h.seq + 1
    IN [m1 EXCEPT !.h.tId = id, !.h.seq = id, !.new = id,
                  !.h.due = t + (IF time # 0 THEN time ELSE m1.h.timeoutRef),
                  !.h.lastActive = IF setLast THEN t ELSE @]

\* bindEvents(), unbindEvents(force)
Bind(m) == IF m.h.bound THEN m ELSE [m EXCEPT !.h.bound = TRUE]
Unbind(m, force) == IF m.h.bound \/ force THEN [m EXCEPT !.h.bound = FALSE] ELSE m

\* getRemainingTime()
Remaining(h, t) ==
    IF h.paused THEN h.remaining
    ELSE LET total == IF h.remaining # 0 THEN h.remaining ELSE h.promptRef + h.timeoutRef
             since == IF h.lastActive # 0 THEN t - h.lastActive ELSE 0
         IN Max0(total - since)

\* togglePrompted()
TogglePrompted(m, t) ==
    LET m1 == IF ~m.h.prompted /\ ~m.h.idle THEN Say(m, "prompt") ELSE m
        m2 == [m1 EXCEPT !.h.remaining = 0, !.h.promptTime = t, !.h.prompted = TRUE]
    IN Create(m2, t, m2.h.promptRef, FALSE)

\* toggleIdle()
ToggleIdle(m, t) ==
    LET m1 == Destroy(m)
        m2 == IF ~m1.h.idle THEN Say(m1, "idle") ELSE m1
        m3 == [m2 EXCEPT !.h.idle = TRUE, !.h.lastIdle = t]
    IN IF StopOnIdle
       THEN IF Fixed THEN [Unbind(m3, FALSE) EXCEPT !.h.prompted = FALSE, !.h.promptTime = 0]
            ELSE Unbind(m3, FALSE)
       ELSE LET m4 == IF Fixed THEN Bind(m3) ELSE m3   \* fix: listen for the return
            IN IF m4.h.prompted THEN [m4 EXCEPT !.h.promptTime = 0, !.h.prompted = FALSE]
               ELSE m4

\* idleTime.current += now() - lastIdle.current, as toggleActive and reset do it
AddIdle(h, t) ==
    IF Fixed /\ h.lastIdle = 0 THEN h
    ELSE [h EXCEPT !.idleTime = @ + (t - h.lastIdle), !.totalIdle = @ + (t - h.lastIdle)]

\* toggleActive()
ToggleActive(m, t) ==
    LET m1 == Destroy(m)
        m2 == IF m1.h.idle \/ m1.h.prompted THEN Say(m1, "active") ELSE m1
        m3 == [m2 EXCEPT !.h = AddIdle([m2.h EXCEPT !.prompted = FALSE, !.promptTime = 0,
                                                    !.idle = FALSE], t)]
    IN Create(Bind(m3), t, 0, TRUE)

\* toggleIdleState(): the timer fired
ToggleIdleState(m, t) ==
    IF ~m.h.idle
    THEN LET elapsed == t - m.h.lastActive
             skipPrompt == (m.h.timeoutRef + m.h.promptRef) < elapsed
         IN IF ~skipPrompt /\ m.h.promptRef > 0 /\ ~m.h.prompted
            THEN TogglePrompted(m, t)
            ELSE ToggleIdle(m, t)
    ELSE ToggleActive(m, t)

\* start()
Start(m0, t) ==
    LET m1 == Bind(Destroy(m0))
        m2 == [m1 EXCEPT !.h.idle = FALSE, !.h.prompted = FALSE, !.h.paused = FALSE,
                         !.h.remaining = 0, !.h.promptTime = 0]
    IN Create(m2, t, 0, TRUE)

\* reset(). startManually is false.
Reset(m0, t) ==
    LET m1 == Bind(Destroy(m0))
        m2 == [m1 EXCEPT !.h = [AddIdle([m1.h EXCEPT !.lastReset = t], t) EXCEPT
                                  !.idleTime = 0, !.idle = FALSE, !.prompted = FALSE,
                                  !.paused = FALSE, !.remaining = 0, !.promptTime = 0]]
    IN Create(m2, t, 0, TRUE)

\* activate()
Activate(m0, t) ==
    LET m1 == Bind(Destroy(m0))
        m2 == IF m1.h.idle \/ m1.h.prompted THEN ToggleActive(m1, t) ELSE m1
        m3 == [m2 EXCEPT !.h.idle = FALSE, !.h.prompted = FALSE, !.h.paused = FALSE,
                         !.h.remaining = 0, !.h.promptTime = 0, !.h.lastReset = t]
    IN Create(m3, t, 0, TRUE)

\* pause()
Pause(m0, t) ==
    IF m0.h.paused THEN m0
    ELSE LET h == m0.h
             rem == IF (Fixed \/ FixPhase) /\ ~h.prompted /\ Remaining(h, t) > h.promptRef
                    THEN Remaining(h, t) - h.promptRef   \* the time to the prompt
                    ELSE Remaining(h, t)
         IN Destroy(Unbind([m0 EXCEPT !.h.remaining = rem, !.h.paused = TRUE], FALSE))

\* resume()
Resume(m0, t) ==
    IF ~m0.h.paused THEN m0
    ELSE LET m1 == [m0 EXCEPT !.h.paused = FALSE]
             m2 == IF ~m1.h.prompted THEN Bind(m1) ELSE m1
             m3 == IF ~m2.h.idle
                   THEN Create(m2, t, IF Fixed /\ m2.h.remaining = 0 THEN 1 ELSE m2.h.remaining, TRUE)
                   ELSE m2   \* createTimeout(0) falls back to the whole timeout
         IN IF m3.h.promptTime # 0 THEN [m3 EXCEPT !.h.promptTime = t] ELSE m3

\* The effect that reads timeout, promptBeforeIdle, promptTimeout, startManually, disabled.
\* `timeout` is that of the render that made the effect.
OptsEffect(h, t, timeout) ==
    LET h2 == IF PromptBefore > 0
              THEN [h EXCEPT !.timeoutRef = timeout - PromptBefore, !.promptRef = PromptBefore]
              ELSE [h EXCEPT !.timeoutRef = timeout, !.promptRef = 0]
    IN IF h2.firstLoad \/ (Fixed /\ h2.paused) THEN M0(h2)
       ELSE LET m1 == IF h2.idle \/ (Fixed /\ h2.prompted) THEN Say(M0(h2), "active") ELSE M0(h2)
            IN Start(m1, t)

\* The effect of `disabled`: after the first load it calls start().
DisabledEffect(h, t) == IF h.firstLoad THEN M0(h) ELSE Start(M0(h), t)

\* The handleEvent effect: rebind the listeners to a handler of this render.
HandlerEffect(h, debounce) ==
    LET m1 == M0(h)
        wasBound == h.bound
        m2 == IF wasBound THEN Unbind(m1, FALSE) ELSE m1
        m3 == [m2 EXCEPT !.h.hDeb = debounce]
    IN IF wasBound THEN Bind(m3) ELSE m3

\* callOnAction(event): a debounced onAction restarts its timer, others call at once.
\* A debounced one is told apart by the debounce value of the render that made it.
CallOnAction(m, t, d) ==
    IF d = 0 THEN Say(m, "action")
    ELSE LET n == m.h.debSeq + 1
             m1 == IF m.h.debN[d] # 0 THEN [m EXCEPT !.dclear = @ \union {<<d, m.h.debN[d]>>}] ELSE m
         IN [m1 EXCEPT !.h.debSeq = n, !.h.debN[d] = n, !.h.debDue[d] = t + DebWait,
                       !.dnew = <<d, n>>]

\* eventHandler(event): a throttled document event (eventsThrottle = 0 here).
EventHandler(h, t) ==
    LET m0 == M0(h)
        m1 == IF ~StartOnMount /\ h.lastActive = 0
              THEN Say([m0 EXCEPT !.h.lastActive = t], "active") ELSE m0
        m2 == CallOnAction(m1, t, h.hDeb)
    IN IF m2.h.prompted THEN m2
       ELSE LET m3 == Destroy(m2)
                elapsed == t - m3.h.lastActive
            IN IF (m3.h.idle /\ ~StopOnIdle) \/ (~m3.h.idle /\ elapsed >= m3.h.timeoutRef)
               THEN ToggleIdleState(m3, t)
               ELSE Create([m3 EXCEPT !.h.paused = FALSE, !.h.remaining = 0, !.h.promptTime = 0],
                           t, 0, TRUE)

\* The cleanup of the mount effect: callOnAction.cancel(), destroyTimeout(),
\* unbindEvents(true). `d` is the debounce value of the render of the effect.
UnmountCleanup(h, d) ==
    LET m1 == M0(h)
        m2 == IF d # 0 /\ h.debN[d] # 0
              THEN [m1 EXCEPT !.dclear = {<<d, h.debN[d]>>}, !.h.debN[d] = 0] ELSE m1
        m3 == IF Fixed THEN [m2 EXCEPT !.dclear = {<<e, h.debN[e]>> : e \in {x \in DebIds : h.debN[x] # 0}},
                                       !.h.debN = [e \in DebIds |-> 0]] ELSE m2
    IN Unbind(Destroy(m3), TRUE)

\* The debounced onAction's timer fired.
DebFire(m, d, n) ==
    IF m.h.debN[d] = n THEN Say([m EXCEPT !.h.debN[d] = 0], "action") ELSE m
====

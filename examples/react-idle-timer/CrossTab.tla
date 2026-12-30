---- MODULE CrossTab ----
(***************************************************************************)
(* react-idle-timer 5.7.3 with crossTab: two tabs on one channel name.      *)
(* Source: https://github.com/SupremeTechnopriest/react-idle-timer/blob/51bd8cbed842b151dfbbeb96af047ac5a6fc9b7b/src/TabManager/index.ts *)
(* and the crossTab parts of src/useIdleTimer.tsx.                          *)
(*                                                                         *)
(*   function Tab() {                                                      *)
(*     useIdleTimer({ timeout, crossTab: true, syncTimers, onIdle, onActive }); *)
(*   }                                                                     *)
(*   function App() { return <><Tab/>{openB && <Tab/>}</>; } // a button opens B *)
(*                                                                         *)
(* A tab is an instance of Tab, so StrictMode replays its effects. What a   *)
(* tab's hook keeps (world.t[x]) is in the world: one TabManager and one    *)
(* set of refs for each tab. A message between tabs is a world event: a    *)
(* task of the sender that, once it runs, hands the oldest message of that   *)
(* sender and receiver to the receiver's manager (the channel is FIFO). Timers *)
(* are one task for each tab (see `timer` in Act). There is no              *)
(* prompt and no pause here: IdleTimer.tla has them.                        *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS Timeout, SyncTimers, LateB, MaxActs, MaxNow, Fixed
\* Fixed: a tab that registers is answered by the tabs that are there (a REGISTER makes
\* each of them send its state), so that a new tab knows them; and a tab whose registry entry
\* says IDLE (its timer ran out while another tab was active) says ACTIVE when its user
\* is active again, as it does with syncTimers.

Tabs == {"A", "B"}
Pairs == Tabs \X Tabs

T0 == [idle |-> FALSE, tId |-> 0, due |-> 0, seq |-> 0, tPend |-> FALSE, mgr |-> FALSE, allIdle |-> FALSE,
       reg |-> [x \in Tabs |-> "none"]]

App == Element("App", NoProps)

World == [now |-> 1, t |-> [x \in Tabs |-> T0], q |-> [p \in Pairs |-> <<>>],
          calls |-> <<>>, lastAct |-> [x \in Tabs |-> 0], acts |-> 0, openB |-> ~LateB]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<Element("Tab", [id |-> "A"]),
                  IF state.openB THEN Element("Tab", [id |-> "B"]) ELSE Hole>>, <<>>,
                IF LateB /\ ~w.openB THEN {"openB"} ELSE {})
    ELSE Output(<<>>,
                <<PassiveEffect("mount", <<>>), PassiveEffect("manager", <<>>),
                  PassiveEffect("start", <<>>)>>,
                IF w.acts < MaxActs THEN {"activity"} ELSE {})

Hooks(type, props) == IF type = "App" THEN [openB |-> ~LateB] ELSE [none |-> 0]

----------------------------------------------------------------------------
\* st = [w, new]: the world, and the tasks the operator started.
S0(w) == [w |-> w, new |-> <<>>]

Upd(st, x, f, v) == [st EXCEPT !.w.t[x][f] = v]
Mgr(st, x) == st.w.t[x]

\* One delivery task for each message sent: the task finishes in any order, and
\* takes the oldest message of its channel.
SetToSeq(S, x) == LET RECURSIVE F(_)
                      F(T) == IF T = {} THEN <<>>
                              ELSE LET y == CHOOSE z \in T : TRUE
                                   IN <<Task("deliver", <<x, y>>)>> \o F(T \ {y})
                  IN F(S)

\* manager.send(action): to each other tab with a manager, in order.
Send(st, x, a) ==
    LET others == {y \in Tabs : y # x /\ st.w.t[y].mgr}
    IN IF ~st.w.t[x].mgr THEN st   \* a closed channel throws, and send() ignores it
       ELSE [st EXCEPT !.w.q = [p \in Pairs |->
                 IF p[1] = x /\ p[2] \in others THEN Append(@[p], a) ELSE @[p]],
                       !.new = @ \o SetToSeq(others, x)]

Call(st, x, c) ==
    [st EXCEPT !.w.calls = Append(@, [tab |-> x, cb |-> c, at |-> st.w.now,
        othersActive |-> \E y \in Tabs \ {x} :
             st.w.lastAct[y] # 0 /\ st.w.lastAct[y] < st.w.now /\
             st.w.now - st.w.lastAct[y] < Timeout])]

\* destroyTimeout(), createTimeout()
Destroy(st, x) == Upd(st, x, "tId", 0)
Create(st, x) ==
    LET s1 == Destroy(st, x)
        id == s1.w.t[x].seq + 1
        s2 == Upd(Upd(Upd(s1, x, "seq", id), x, "tId", id), x, "due", s1.w.now + Timeout)
    IN IF s2.w.t[x].tPend THEN s2   \* a task of this tab is in flight: it checks `due` when it ends
       ELSE [Upd(s2, x, "tPend", TRUE) EXCEPT !.new = Append(@, Task("timer", x))]

\* toggleIdle(), toggleActive()
ToggleIdle(st, x) ==
    LET s1 == Destroy(st, x)
        s2 == IF ~s1.w.t[x].idle THEN Call(s1, x, "idle") ELSE s1
    IN Upd(s2, x, "idle", TRUE)
ToggleActive(st, x) ==
    LET s1 == Destroy(st, x)
        s2 == IF s1.w.t[x].idle THEN Call(s1, x, "active") ELSE s1
    IN Create(Upd(s2, x, "idle", FALSE), x)

SetReg(st, x, y, v) == [st EXCEPT !.w.t[x].reg[y] = v]
\* every v of registry.values() is IDLE
EveryIdle(st, x) == \A y \in Tabs : st.w.t[x].reg[y] # "none" => st.w.t[x].reg[y] = "IDLE"

\* manager.idle(token), manager.active(token), manager.start(token)
MIdle(st, x, tok) ==
    LET s1 == SetReg(st, x, tok, "IDLE")
        s2 == IF tok = x THEN Send(s1, x, [a |-> "IDLE", from |-> x]) ELSE s1
    IN IF ~s2.w.t[x].allIdle /\ EveryIdle(s2, x)
       THEN ToggleIdle(Upd(s2, x, "allIdle", TRUE), x)
       ELSE s2
MActive(st, x, tok) ==
    LET s1 == SetReg(Upd(st, x, "allIdle", FALSE), x, tok, "ACTIVE")
        s2 == IF tok = x THEN Send(s1, x, [a |-> "ACTIVE", from |-> x]) ELSE s1
    IN ToggleActive(s2, x)    \* some value is ACTIVE: options.onActive()
\* start(remote)
StartLocal(st, x) == Create(Upd(Destroy(st, x), x, "idle", FALSE), x)
MStart(st, x, tok) ==
    LET s1 == SetReg(Upd(st, x, "allIdle", FALSE), x, tok, "ACTIVE")
    IN IF tok = x THEN Send(s1, x, [a |-> "START", from |-> x]) ELSE StartLocal(s1, x)

\* new TabManager(): its own entry is ACTIVE, and it sends REGISTER.
NewManager(st, x) ==
    LET s1 == [st EXCEPT !.w.t[x].mgr = TRUE,
                         !.w.t[x].reg = [y \in Tabs |-> IF y = x THEN "ACTIVE" ELSE "none"]]
    IN Send(s1, x, [a |-> "REGISTER", from |-> x])

\* manager.close(): DEREGISTER, then the channel is closed.
Close(st, x) ==
    IF ~st.w.t[x].mgr THEN st
    ELSE Upd(Send(st, x, [a |-> "DEREGISTER", from |-> x]), x, "mgr", FALSE)

\* The message listener of the manager of tab x.
Receive(st, x, m) ==
    IF ~st.w.t[x].mgr THEN st
    ELSE CASE m.a = "REGISTER" ->
                LET s1 == SetReg(st, x, m.from, "IDLE")
                IN IF Fixed THEN Send(s1, x, [a |-> IF s1.w.t[x].idle THEN "IDLE" ELSE "ACTIVE", from |-> x])
                   ELSE s1
           [] m.a = "DEREGISTER" -> SetReg(st, x, m.from, "none")
           [] m.a = "IDLE" -> MIdle(st, x, m.from)
           [] m.a = "ACTIVE" -> MActive(st, x, m.from)
           [] m.a = "START" -> MStart(st, x, m.from)

\* The document event in tab x: eventHandler().
UserActivity(st, x) ==
    LET s0 == [st EXCEPT !.w.lastAct[x] = st.w.now, !.w.acts = @ + 1]
        s1 == Destroy(s0, x)
    IN IF s1.w.t[x].idle
       THEN MActive(s1, x, x)                          \* toggleIdleState(): manager.active()
       ELSE LET s2 == Create(s1, x)
            IN IF SyncTimers \/ (Fixed /\ s2.w.t[x].reg[x] = "IDLE")
               THEN MActive(s2, x, x) ELSE s2   \* sendSyncEvent.current()

Done(st) == Result(st.w, <<>>, st.new)

Act(type, action, ctx, w) ==
    LET x == IF type = "Tab" THEN ctx.props.id ELSE "A"
    IN CASE action = <<"event", "openB">> ->
              Result([w EXCEPT !.openB = TRUE], <<Set(ctx.self, "openB", TRUE)>>, <<>>)
         [] action[1] = "event" /\ w.t[x].mgr = FALSE -> Nothing(w)   \* before the effects, or closed
         [] action = <<"event", "activity">> ->
              IF passive # <<>> \/ w.acts >= MaxActs THEN Nothing(w) ELSE Done(UserActivity(S0(w), x))
         \* useEffect(() => { ...; return () => { manager.current.close(); destroyTimeout(); ... } }, [])
         [] action = <<"setup", "mount">> -> Nothing(w)
         [] action = <<"cleanup", "mount">> -> Done(Destroy(Close(S0(w), x), x))
         \* useEffect(() => { manager.current.close(); manager.current = new TabManager(...) }, [...])
         [] action = <<"setup", "manager">> -> Done(NewManager(Close(S0(w), x), x))
         [] action = <<"cleanup", "manager">> -> Nothing(w)
         \* useEffect(() => { ... start() }, [startManually, startOnMount, disabled, firstLoad])
         [] action = <<"setup", "start">> ->
              Done(StartLocal(MStart(S0(w), x, x), x))
         [] action = <<"cleanup", "start">> -> Nothing(w)
         \* A message arrives: the oldest one on the channel from y to x.
         [] action[1] = "task" /\ action[2] = "deliver" ->
              LET from == action[3][1]
                  to == action[3][2]
              IN IF w.q[<<from, to>>] = <<>> THEN Nothing(w)
                 ELSE LET m == Head(w.q[<<from, to>>])
                          st == [S0(w) EXCEPT !.w.q[<<from, to>>] = Tail(@)]
                      IN Done(Receive(st, to, m))
         \* setTimeout(toggleIdleState, timeout): it cannot run before it is due. One task
         \* stands for the timers of a tab: a destroyed timer ends it, a new one waits for it.
         [] action[1] = "task" /\ action[2] = "timer" ->
              LET y == action[3]
              IN IF w.t[y].tId = 0 THEN Nothing([w EXCEPT !.t[y].tPend = FALSE])
                 ELSE IF w.now < w.t[y].due THEN Result(w, <<>>, <<Task("timer", y)>>)
                 ELSE LET st == Upd(Upd(S0(w), y, "tPend", FALSE), y, "tId", 0)
                      IN Done(IF ~w.t[y].idle THEN MIdle(st, y, y) ELSE MActive(st, y, y))

\* Time passes, but not while a message is on its way: a message takes a turn of the event
\* loop, a tick of the clock is a second.
Clock(w) == IF w.now < MaxNow /\ \A p \in Pairs : w.q[p] = <<>> THEN {Nothing([w EXCEPT !.now = @ + 1])} ELSE {}

----------------------------------------------------------------------------
\* A tab is not idle while the user was active in another tab within `timeout` (not in the
\* same tick: a message and a timer of one tick can come in any order).
NoIdleWhileOtherActive == \A i \in 1..Len(world.calls) :
    world.calls[i].cb = "idle" => ~world.calls[i].othersActive

\* Not an invariant of the hook: it shows that the model can reach onIdle (the check can fail).
NeverIdle == \A i \in 1..Len(world.calls) : world.calls[i].cb # "idle"

BNeverIdle == \A i \in 1..Len(world.calls) : ~(world.calls[i].cb = "idle" /\ world.calls[i].tab = "B")

Small == Bounded(3, 10) /\ world.now <= MaxNow

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     tabs |-> [x \in Tabs |-> [idle |-> world.t[x].idle, tId |-> world.t[x].tId, due |-> world.t[x].due,
                               reg |-> world.t[x].reg, allIdle |-> world.t[x].allIdle, mgr |-> world.t[x].mgr]],
     q |-> world.q, now |-> world.now, calls |-> world.calls, lastAct |-> world.lastAct]
====

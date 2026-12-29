------------------------- MODULE CSSTransition -------------------------
(***************************************************************************)
(* <CSSTransition> over <Transition> of react-transition-group 4.4.5       *)
(* (src/Transition.js, src/CSSTransition.js), without a TransitionGroup.   *)
(* One class stands for the pair, because CSSTransition only forwards      *)
(* props and adds class names in the callbacks Transition calls.           *)
(*                                                                          *)
(* A parent ("Page") holds `in` and can toggle it, re-render, and unmount  *)
(* the transition. Each Transition.js method is one case of Act, and the   *)
(* source name is next to it. Constants of the .cfg are props the parent   *)
(* passes: Enter, Exit (the `enter` and `exit` props), UnmountOnExit,      *)
(* Appear, StartIn (the first `in`). Fixed = TRUE is the change described  *)
(* in docs/bugs-found/react-transition-group.md: onEntered also removes the *)
(* exit classes, and onExited the enter and appear classes.                 *)
(*                                                                          *)
(* this.setState(next, callback) is modelled as two fields of the state,   *)
(* `status` and `cb`: the callback of that update, a fresh <<kind, id,     *)
(* appearing>>. componentDidUpdate runs it (React.tla does not model the   *)
(* callback of setState, see the gap issue in the PR) after its own work,   *)
(* as React does, when `cb` is not the one of the previous commit.         *)
(* this.nextCallback is world.nextCb, and its `active` flag is membership  *)
(* of world.active. A timer is Task("end", [id, kind, ap]) and can fire    *)
(* in any order against the others. A timer that was cancelled still       *)
(* fires, and finds its id inactive, as in the source.                     *)
(*                                                                          *)
(* The DOM node is world.dom, the set of its class names, and             *)
(* world.applied is CSSTransition.appliedClasses.                          *)
(*                                                                          *)
(* Not modelled: addEndListener, nodeRef (findDOMNode is always the node),  *)
(* `timeout` of null or a different timeout for enter, exit and appear,     *)
(* the `disabled` config, class names given as an object, children as a    *)
(* function, the user's own callbacks.                                      *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS Enter, Exit, UnmountOnExit, Appear, StartIn, MaxEvents, Fixed

App == Element("Page", NoProps)

Types == {"appear", "enter", "exit"}
NoClasses == [base |-> {}, active |-> {}, done |-> {}]

World == [dom |-> {},                       \* class names of the node
          applied |-> [t \in Types |-> NoClasses],
          nextCb |-> 0, lastId |-> 2,       \* this.nextCallback, and the last id
          timer |-> {},                    \* the timer of nextCallback, if any
          events |-> 0,
          closed |-> FALSE,                 \* the transition was unmounted
          afterUnmount |-> FALSE]           \* a callback ran after that

Page == "Page"
Props(s) == [in |-> s.in, v |-> s.v, enter |-> Enter, exit |-> Exit,
             unmountOnExit |-> UnmountOnExit, appear |-> Appear]

View(type, props, state, w) ==
    IF type = Page
    THEN Output(<<IF state.open THEN Element("Transition", Props(state)) ELSE Hole>>,
                <<>>,
                IF ~state.open THEN {}
                ELSE IF w.events >= MaxEvents THEN {"close"}
                ELSE {"toggle", "rerender", "close"})
    ELSE Output(<<>>, <<>>, {})

\* constructor(props, context)
Hooks(type, props) ==
    IF type = Page THEN [open |-> TRUE, in |-> StartIn, v |-> 0]
    ELSE ClassState(
           [status |-> IF props.in THEN (IF props.appear THEN "exited" ELSE "entered")
                       ELSE IF props.unmountOnExit THEN "unmounted" ELSE "exited",
            appearStatus |-> IF props.in /\ props.appear THEN "entering" ELSE "none",
            cb |-> <<"none", 0, FALSE>>],
           {"getDerivedStateFromProps", "componentDidMount", "componentDidUpdate",
            "componentWillUnmount"})

\* static getDerivedStateFromProps({ in: nextIn }, prevState)
Derive(fn, value, arg) ==
    IF fn = "getDerivedStateFromProps"
    THEN IF arg.props.in /\ value.status = "unmounted"
         THEN [value EXCEPT !.status = "exited"] ELSE value
    ELSE value

----------------------------------------------------------------------------
\* The pieces of one Act: a step is [w, ups, tasks, cx], and Then composes
\* them. cx is the timers that clearing a callback leaves inert; the model
\* cancels them, which is the same, and keeps the search finite.
Step(w) == [w |-> w, ups |-> <<>>, tasks |-> <<>>, cx |-> {}]
Then(s, F(_)) ==
    LET t == F(s.w)
    IN [w |-> t.w, ups |-> s.ups \o t.ups, tasks |-> s.tasks \o t.tasks, cx |-> s.cx \cup t.cx]
Out(s) ==
    IF s.ups = <<>> /\ s.tasks = <<>> /\ s.cx = {} THEN Nothing(s.w)
    ELSE Cancel(Result(s.w, s.ups, s.tasks), s.cx)

\* CSSTransition's addClass(node, type, phase) and removeClasses(node, type)
Names(type, phase) ==
    LET base == IF phase = "base" THEN type
                ELSE IF phase = "active" THEN type \o "-active"
                ELSE type \o "-done"
    IN IF type = "appear" /\ phase = "done" THEN {base, "enter-done"} ELSE {base}
AddClass(w, type, phase) ==
    [w EXCEPT !.dom = @ \cup Names(type, phase),
              !.applied[type][phase] = Names(type, phase)]
RemoveClasses(w, type) ==
    LET a == w.applied[type]
    IN [w EXCEPT !.dom = @ \ (a.base \cup a.active \cup a.done),
                 !.applied[type] = NoClasses]

\* CSSTransition.onEnter, onEntering, onEntered, onExit, onExiting, onExited
OnEnter(w, ap) == AddClass(RemoveClasses(w, "exit"), IF ap THEN "appear" ELSE "enter", "base")
OnEntering(w, ap) == AddClass(w, IF ap THEN "appear" ELSE "enter", "active")
OnEntered(w, ap) ==
    LET t == IF ap THEN "appear" ELSE "enter"
        w0 == IF Fixed THEN RemoveClasses(w, "exit") ELSE w
    IN AddClass(RemoveClasses(w0, t), t, "done")
OnExit(w) == AddClass(RemoveClasses(RemoveClasses(w, "appear"), "enter"), "exit", "base")
OnExiting(w) == AddClass(w, "exit", "active")
OnExited(w) ==
    LET w0 == IF Fixed THEN RemoveClasses(RemoveClasses(w, "appear"), "enter") ELSE w
    IN AddClass(RemoveClasses(w0, "exit"), "exit", "done")

\* The next callback id: any two in a row differ, which is all that is used.
NextId(w) == 3 - w.lastId

\* cancelNextCallback(): the pending callback goes inactive, and so does its timer.
CancelNext(w) ==
    [w |-> [w EXCEPT !.nextCb = 0, !.timer = {}], ups |-> <<>>, tasks |-> <<>>,
     cx |-> {Task("end", a) : a \in w.timer}]

\* safeSetState(next, callback): a state update with a fresh callback.
SafeSetState(self, st, kind, ap, w) ==
    LET id == NextId(w)
    IN [w |-> [w EXCEPT !.lastId = id, !.nextCb = id],
        ups |-> <<Set(self, "status", st), Set(self, "cb", <<kind, id, ap>>)>>,
        tasks |-> <<>>, cx |-> {}]

\* onTransitionEnd(timeout, handler): setNextCallback(handler); setTimeout(...)
OnTransitionEnd(kind, ap, w) ==
    LET id == NextId(w)
        a == [id |-> id, kind |-> kind, ap |-> ap]
    IN [w |-> [w EXCEPT !.lastId = id, !.nextCb = id, !.timer = {a}],
        ups |-> <<>>, tasks |-> <<Task("end", a)>>, cx |-> {}]

\* performEnter(mounting)
PerformEnter(self, props, mounting, w) ==
    IF ~mounting /\ ~props.enter
    THEN SafeSetState(self, "entered", "enteredNow", FALSE, w)
    ELSE SafeSetState(self, "entering", "entering", mounting,
                      OnEnter(w, mounting))     \* this.props.onEnter(node, appearing)

\* performExit()
PerformExit(self, props, w) ==
    IF ~props.exit
    THEN SafeSetState(self, "exited", "exitedNow", FALSE, w)
    ELSE SafeSetState(self, "exiting", "exiting", FALSE, OnExit(w))

\* updateStatus(mounting, nextStatus)
UpdateStatus(self, props, cur, mounting, next, w) ==
    IF next # "none"
    THEN LET c == CancelNext(w)
             t == IF next = "entering" THEN PerformEnter(self, props, mounting, c.w)
                  ELSE PerformExit(self, props, c.w)
         IN [t EXCEPT !.cx = c.cx]
    ELSE IF props.unmountOnExit /\ cur = "exited"
         THEN [Step(w) EXCEPT !.ups = <<Set(self, "status", "unmounted")>>]
         ELSE Step(w)

\* The callback of safeSetState, once nextCallback's `active` is checked.
RunCallback(self, cb, w0) ==
    LET kind == cb[1] ap == cb[3]
        w == [w0 EXCEPT !.afterUnmount = @ \/ w0.closed]
    IN CASE kind = "entering" ->                  \* this.props.onEntering; onTransitionEnd
              Then(Step(OnEntering(w, ap)), LAMBDA w2 : OnTransitionEnd("entered", ap, w2))
         [] kind = "exiting" ->                   \* this.props.onExiting; onTransitionEnd
              Then(Step(OnExiting(w)), LAMBDA w2 : OnTransitionEnd("exited", FALSE, w2))
         [] kind \in {"entered", "enteredNow"} -> Step(OnEntered(w, ap))
         [] kind \in {"exited", "exitedNow"} -> Step(OnExited(w))

\* nextCallback(): runs once, and only while active.
Fire(self, cb, w) ==
    IF cb[2] = w.nextCb
    THEN RunCallback(self, cb, [w EXCEPT !.nextCb = 0])
    ELSE Step(w)

Act(type, action, ctx, w) ==
    LET s == ctx.state
        bump == [w EXCEPT !.events = @ + 1]
    IN IF type = Page THEN
         CASE action = <<"event", "toggle">> ->
                Result(bump, <<Set(ctx.self, "in", ~s.in), Set(ctx.self, "v", s.v + 1)>>, <<>>)
           [] action = <<"event", "rerender">> ->
                Result(bump, <<Set(ctx.self, "v", s.v + 1)>>, <<>>)
           [] action = <<"event", "close">> ->
                Result(bump, <<Set(ctx.self, "open", FALSE)>>, <<>>)
       ELSE
         CASE action = <<"componentDidMount">> ->
                \* this.updateStatus(true, this.appearStatus)
                \* (StrictMode's unmount and mount again make `closed` false again.)
                Out(UpdateStatus(ctx.self, ctx.props, s.status, TRUE, s.appearStatus,
                                 [w EXCEPT !.closed = FALSE]))
           [] action[1] = "componentDidUpdate" ->
                LET prevProps == action[2] prevState == action[3]
                    next == IF prevProps = ctx.props THEN "none"
                            ELSE IF ctx.props.in
                                 THEN IF s.status \notin {"entering", "entered"} THEN "entering" ELSE "none"
                                 ELSE IF s.status \in {"entering", "entered"} THEN "exiting" ELSE "none"
                    \* a fresh node when the transition was unmounted before
                    w1 == IF prevState.status = "unmounted" /\ s.status # "unmounted"
                          THEN [w EXCEPT !.dom = {}] ELSE w
                    first == UpdateStatus(ctx.self, ctx.props, s.status, FALSE, next, w1)
                IN IF s.cb # prevState.cb /\ s.cb[1] # "none"
                   THEN Out(Then(first, LAMBDA w2 : Fire(ctx.self, s.cb, w2)))
                   ELSE Out(first)
           [] action = <<"componentWillUnmount">> ->
                LET c == CancelNext(w)
                IN Out([c EXCEPT !.w = [@ EXCEPT !.closed = TRUE]])
           [] action[1] = "task" ->
                \* setTimeout(this.nextCallback, timeout) fires: the callback runs the
                \* handler of onTransitionEnd, a safeSetState to the final status.
                LET a == action[3]
                IN IF a.id = w.nextCb
                   THEN LET w1 == [w EXCEPT !.nextCb = 0, !.timer = {},
                                            !.afterUnmount = @ \/ w.closed]
                        IN Out(SafeSetState(ctx.self, a.kind, a.kind, a.ap, w1))
                   ELSE Nothing(w)

----------------------------------------------------------------------------
Settled == Quiescent /\ world.nextCb = 0 /\ ~world.closed

\* After `in` stops changing, the transition ends where `in` says.
StatusFollowsIn ==
    Settled => \A p \in Instances("Transition") :
        IF PropsOf(p).in THEN StateOf(p).status = "entered"
        ELSE StateOf(p).status = IF UnmountOnExit THEN "unmounted" ELSE "exited"

\* A status that is a transition in progress has a timer that will end it.
NeverStuck ==
    Quiescent => \A p \in Instances("Transition") :
        StateOf(p).status \in {"entering", "exiting"} => world.timer # {}

\* At rest the node carries the classes of its status and no others.
ClassesFollowStatus ==
    Settled => \A p \in Instances("Transition") :
        CASE StateOf(p).status = "entered" -> world.dom \subseteq {"enter-done", "appear-done"}
          [] StateOf(p).status = "exited" -> world.dom \subseteq {"exit-done"}
          [] OTHER -> TRUE

\* Once the transition is unmounted, none of its callbacks runs.
NoCallbackAfterUnmount == ~world.afterUnmount

Small == Bounded(2, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================

------------------------- MODULE TransitionGroup -------------------------
(***************************************************************************)
(* <TransitionGroup> of react-transition-group 4.4.5 (src/TransitionGroup.js,*)
(* src/utils/ChildMapping.js) with two keyed <Transition> children         *)
(* (src/Transition.js), "a" and "b", that a parent adds and removes.       *)
(*                                                                          *)
(* Group: this.state["children"] is state["children"], a status for each key:     *)
(* "none" (no entry), "in" (a child whose `in` is true) and "out" (a child  *)
(* that is leaving, `in` false). getDerivedStateFromProps, which calls     *)
(* getInitialChildMapping and getNextChildMapping, is Derive. handleExited  *)
(* is Exited below, and this.mounted and the group's own this.props are in  *)
(* the world: world.mounted, world.keys (written by the group's             *)
(* componentDidMount and componentDidUpdate, that is, this.props as of the  *)
(* last commit), and world.group, the group's instance, which handleExited  *)
(* calls this.setState(updater) on.                                         *)
(*                                                                          *)
(* Item: Transition.js as in CSSTransition.tla, without class names, once   *)
(* for each key. Its `context.isMounting` is the prop `mounting` the group  *)
(* gives it from its state.contextValue. The timers, nextCallback and the  *)
(* callback of setState are modelled as there (see that file). The user's   *)
(* onExited of the child is not modelled.                                   *)
(*                                                                          *)
(* Constants: Enter, Exit, Appear are the `enter`, `exit`, `appear` props   *)
(* of the group, and StartKeys the keys of the first render.                *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS Enter, Exit, Appear, StartA, StartB, MaxEvents

App == Element("Page", NoProps)
Keys == {"a", "b"}
Page == "Page"
Group == "Group"
Item == "Item"

World == [nextCb |-> [k \in Keys |-> 0], lastId |-> [k \in Keys |-> 2],
          timer |-> [k \in Keys |-> {}],
          mounted |-> FALSE, keys |-> {}, group |-> "none",
          events |-> 0, closed |-> FALSE,
          gone |-> {},                 \* keys whose Item was removed and not shown again
          exitedRuns |-> 0]

ItemProps(k, st, mounting) ==
    [k |-> k, in |-> st = "in", mounting |-> mounting,
     appear |-> Appear, enter |-> Enter, exit |-> Exit]

ItemOrHole(k, children, mounting) ==
    IF children[k] = "none" THEN Hole
    ELSE KeyedElement(Item, k, ItemProps(k, children[k], mounting))

View(type, props, state, w) ==
    IF type = Page
    THEN Output(<<IF state.open
                  THEN Element(Group, [keys |-> state.keys, v |-> state.v]) ELSE Hole>>,
                <<>>,
                IF ~state.open THEN {}
                ELSE IF w.events >= MaxEvents THEN {"close"}
                ELSE {"toggleA", "toggleB", "close"})
    ELSE IF type = Group
    THEN Output(<<ItemOrHole("a", state["children"], state["mounting"]),
                  ItemOrHole("b", state["children"], state["mounting"])>>, <<>>, {})
    ELSE Output(<<>>, <<>>, {})

\* getChildMapping(props.children): a status "in" for each key of the props
InitialMapping(keys) == [k \in Keys |-> IF k \in keys THEN "in" ELSE "none"]

Hooks(type, props) ==
    IF type = Page THEN [open |-> TRUE, keys |-> {k \in Keys : (k = "a" /\ StartA) \/ (k = "b" /\ StartB)}, v |-> 0]
    ELSE IF type = Group
    THEN ClassState([children |-> [a |-> "none", b |-> "none"], firstRender |-> TRUE,
                     mounting |-> TRUE],
                    {"getDerivedStateFromProps", "componentDidMount", "componentDidUpdate",
                     "componentWillUnmount"})
    ELSE LET appear == IF ~props.mounting THEN props.enter ELSE props.appear
         IN ClassState(
              [status |-> IF props.in THEN (IF appear THEN "exited" ELSE "entered") ELSE "exited",
               appearStatus |-> IF props.in /\ appear THEN "entering" ELSE "none",
               cb |-> <<"none", 0, FALSE>>],
              {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})

\* static getDerivedStateFromProps(nextProps, { children, firstRender }),
\* and the updater of handleExited.
Derive(fn, value, arg) ==
    IF fn = "getDerivedStateFromProps" THEN
        LET keys == arg.props.keys
            prev == value["children"]
            NextOf(k) ==
                IF value["firstRender"] THEN IF k \in keys THEN "in" ELSE "none"      \* getInitialChildMapping
                ELSE IF k \in keys /\ prev[k] \in {"none", "out"} THEN "in"        \* entering
                ELSE IF k \notin keys /\ prev[k] = "in" THEN "out"                  \* leaving
                ELSE prev[k]                                                       \* unchanged
        IN [value EXCEPT !["children"] = [a |-> NextOf("a"), b |-> NextOf("b")],
                         !["firstRender"] = FALSE]
    ELSE IF fn = "removeKey" THEN [value EXCEPT ![arg] = "none"]    \* delete children[child.key]
    ELSE value

----------------------------------------------------------------------------
\* Steps as in CSSTransition.tla: [w, ups, tasks, cx].
Step(w) == [w |-> w, ups |-> <<>>, tasks |-> <<>>, cx |-> {}]
Then(s, F(_)) ==
    LET t == F(s.w)
    IN [w |-> t.w, ups |-> s.ups \o t.ups, tasks |-> s.tasks \o t.tasks, cx |-> s.cx \cup t.cx]
Out(s) ==
    IF s.ups = <<>> /\ s.tasks = <<>> /\ s.cx = {} THEN Nothing(s.w)
    ELSE Cancel(Result(s.w, s.ups, s.tasks), s.cx)

NextId(w, k) == 3 - w.lastId[k]

CancelNext(w, k) ==
    [w |-> [w EXCEPT !.nextCb[k] = 0, !.timer[k] = {}], ups |-> <<>>, tasks |-> <<>>,
     cx |-> {Task("end", a) : a \in w.timer[k]}]

SafeSetState(self, k, st, kind, ap, w) ==
    LET id == NextId(w, k)
    IN [w |-> [w EXCEPT !.lastId[k] = id, !.nextCb[k] = id],
        ups |-> <<Set(self, "status", st), Set(self, "cb", <<kind, id, ap>>)>>,
        tasks |-> <<>>, cx |-> {}]

OnTransitionEnd(k, kind, ap, w) ==
    LET id == NextId(w, k)
        a == [id |-> id, kind |-> kind, ap |-> ap]
    IN [w |-> [w EXCEPT !.lastId[k] = id, !.nextCb[k] = id, !.timer[k] = {a}],
        ups |-> <<>>, tasks |-> <<Task("end", a)>>, cx |-> {}]

\* performEnter(mounting): the appearing flag is context.isMounting.
PerformEnter(self, props, mounting, w) ==
    IF ~mounting /\ ~props.enter
    THEN SafeSetState(self, props.k, "entered", "enteredNow", FALSE, w)
    ELSE SafeSetState(self, props.k, "entering", "entering", props.mounting, w)

PerformExit(self, props, w) ==
    IF ~props.exit
    THEN SafeSetState(self, props.k, "exited", "exitedNow", FALSE, w)
    ELSE SafeSetState(self, props.k, "exiting", "exiting", FALSE, w)

UpdateStatus(self, props, mounting, next, w) ==
    IF next # "none"
    THEN LET c == CancelNext(w, props.k)
             t == IF next = "entering" THEN PerformEnter(self, props, mounting, c.w)
                  ELSE PerformExit(self, props, c.w)
         IN [t EXCEPT !.cx = c.cx]
    ELSE Step(w)

\* handleExited(child, node), bound as props.onExited: runs after the exit.
Exited(k, w) ==
    IF k \in w.keys THEN Step(w)                         \* if (child.key in currentChildMapping) return;
    ELSE IF w.mounted                                    \* if (this.mounted) this.setState(...)
         THEN [Step([w EXCEPT !.exitedRuns = @ + 1]) EXCEPT
                 !.ups = <<Update(w.group, "children", "removeKey", k)>>]
         ELSE Step(w)

RunCallback(self, props, cb, w) ==
    LET kind == cb[1] ap == cb[3] k == props.k
    IN CASE kind = "entering" ->
              Then(Step(w), LAMBDA w2 : OnTransitionEnd(k, "entered", ap, w2))
         [] kind = "exiting" ->
              Then(Step(w), LAMBDA w2 : OnTransitionEnd(k, "exited", FALSE, w2))
         [] kind \in {"entered", "enteredNow"} -> Step(w)
         [] kind \in {"exited", "exitedNow"} -> Exited(k, w)

Fire(self, props, cb, w) ==
    IF cb[2] = w.nextCb[props.k]
    THEN RunCallback(self, props, cb, [w EXCEPT !.nextCb[props.k] = 0])
    ELSE Step(w)

Act(type, action, ctx, w) ==
    LET s == ctx.state
        bump == [w EXCEPT !.events = @ + 1]
    IN IF type = Page THEN
         CASE action[1] = "event" /\ action[2] \in {"toggleA", "toggleB"} ->
                LET k == IF action[2] = "toggleA" THEN "a" ELSE "b"
                IN Result(bump, <<Set(ctx.self, "keys",
                                      IF k \in s.keys THEN s.keys \ {k} ELSE s.keys \cup {k}),
                                  Set(ctx.self, "v", s.v + 1)>>, <<>>)
           [] action = <<"event", "close">> ->
                Result(bump, <<Set(ctx.self, "open", FALSE)>>, <<>>)
       ELSE IF type = Group THEN
         CASE action = <<"componentDidMount">> ->
                \* this.mounted = true; this.setState({ contextValue: { isMounting: false } })
                Result([w EXCEPT !.mounted = TRUE, !.group = ctx.self, !.keys = ctx.props.keys],
                       <<Set(ctx.self, "mounting", FALSE)>>, <<>>)
           [] action[1] = "componentDidUpdate" ->
                Nothing([w EXCEPT !.keys = ctx.props.keys])
           [] action = <<"componentWillUnmount">> -> Nothing([w EXCEPT !.mounted = FALSE])
       ELSE
         LET k == ctx.props.k IN
         CASE action = <<"componentDidMount">> ->
                Out(UpdateStatus(ctx.self, ctx.props, TRUE, s.appearStatus, w))
           [] action[1] = "componentDidUpdate" ->
                LET prevProps == action[2] prevState == action[3]
                    next == IF prevProps = ctx.props THEN "none"
                            ELSE IF ctx.props.in
                                 THEN IF s.status \notin {"entering", "entered"} THEN "entering" ELSE "none"
                                 ELSE IF s.status \in {"entering", "entered"} THEN "exiting" ELSE "none"
                    first == UpdateStatus(ctx.self, ctx.props, FALSE, next, w)
                IN IF s.cb # prevState.cb /\ s.cb[1] # "none"
                   THEN Out(Then(first, LAMBDA w2 : Fire(ctx.self, ctx.props, s.cb, w2)))
                   ELSE Out(first)
           [] action = <<"componentWillUnmount">> ->
                Out(CancelNext(w, k))
           [] action[1] = "task" ->
                LET a == action[3]
                IN IF a.id = w.nextCb[k]
                   THEN LET w1 == [w EXCEPT !.nextCb[k] = 0, !.timer[k] = {}]
                        IN Out(SafeSetState(ctx.self, k, a.kind, a.kind, a.ap, w1))
                   ELSE Nothing(w)

----------------------------------------------------------------------------
Pending == \E k \in Keys : world.nextCb[k] # 0
Settled == Quiescent /\ ~Pending /\ ~world.closed

\* After the parent stops changing its children, the group shows exactly
\* its children, each one entered.
GroupShowsChildren ==
    Settled => \A g \in Instances("Group") :
        {PropsOf(p).k : p \in Instances("Item")} = PropsOf(g).keys

EveryChildEntered ==
    Settled => \A p \in Instances("Item") : StateOf(p).status = "entered"

\* A child that was removed is not kept: no leaving child at rest.
NoGhosts ==
    Settled => \A g \in Instances("Group") : \A k \in Keys :
        StateOf(g).children[k] # "out"

NeverStuck ==
    Quiescent => \A p \in Instances("Item") :
        StateOf(p).status \in {"entering", "exiting"} => world.timer[PropsOf(p).k] # {}

Small == Bounded(3, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================

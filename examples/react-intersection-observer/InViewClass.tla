------------------------------ MODULE InViewClass ------------------------------
(***************************************************************************)
(* The <InView> class component of react-intersection-observer 11.0.1,     *)
(* with function children, in a parent that re-renders.                    *)
(*                                                                         *)
(*   function Parent() {                                                   *)
(*     const [tick, setTick] = useState(0);                                *)
(*     return <InView threshold={[0, 1]} triggerOnce skip={...}            *)
(*                    onChange={(inView) => ...}>                          *)
(*       {({ ref, inView }) => <div ref={ref} />}                          *)
(*     </InView>;                                                          *)
(*   }                                                                     *)
(*                                                                         *)
(* Source: src/InView.tsx at v11.0.1 (aa231b3a23ec000db0edb434693f9661ff   *)
(* 422970). Line numbers in comments are those of that tag. No code is     *)
(* copied.                                                                 *)
(*                                                                         *)
(* componentDidUpdate compares the options of the previous and the next    *)
(* props with !== (InView.tsx:87-102). A threshold written as an array in   *)
(* the JSX is a new array in every render of the parent, so the model      *)
(* gives the prop an identity, `tid`, that is the render number of the     *)
(* parent when InlineArray is TRUE, and 0 when the array is a constant.    *)
(* The options are otherwise equal, so the observer id is always 1.        *)
(***************************************************************************)
EXTENDS ObserveLib

CONSTANTS
    TriggerOnce,     \* triggerOnce of the <InView>
    InlineArray,     \* threshold={[0, 1]} written in the JSX (a new array in every render of the parent)
    InitialInView,   \* initialInView: "true", "false" or Und
    FixCompare,      \* componentDidUpdate compares the contents of threshold
    CanSkip          \* the app can switch skip

App == Element("Parent", NoProps)
World == World0

View(type, props, state, w) ==
    IF type = "InView"
    THEN Output(<<Host(RefCallback("node", <<>>), <<>>)>>,        \* ref={this.handleNode}: one function for the life of the instance
                <<>>, {})
    ELSE Output(<<IF state.open
                  THEN KeyedElement("InView", "A",
                           [el |-> "A", tid |-> IF InlineArray THEN state.tick ELSE 0,
                            skip |-> state.skip])
                  ELSE Hole>>,
                <<>>,
                IF w.n >= MaxEvents THEN {}
                ELSE {"rerender", "scroll", "toggle"} \cup (IF CanSkip THEN {"skip"} ELSE {}))

Hooks(type, props) ==
    IF type = "InView"
    THEN ClassState([inView |-> InitialInView = "true"],           \* this.state, :75-78
                    {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
    ELSE [tick |-> 0, skip |-> FALSE, open |-> TRUE]

(***************************************************************************)
(* The fields of the instance: node, _unobserveCb, lastInView.             *)
(***************************************************************************)
Cell0 == [node |-> NoEl, cb |-> NoH, last |-> InitialInView]
Cell(w, self) == IF self \in DOMAIN w.hk THEN w.hk[self] ELSE Cell0
PutCell(w, self, c) == [w EXCEPT !.hk = Put(@, self, c)]

\* unobserve(), :138-143
Unobs(w, self) ==
    LET c == Cell(w, self)
    IN IF c.cb = NoH THEN w
       ELSE PutCell(Unobserve(w, c.cb), self, [c EXCEPT !.cb = NoH])

\* observeNode(), :108-136
ObserveNode(w, self, props) ==
    LET c == Cell(w, self)
        last == IF c.last = Und THEN InitialInView ELSE c.last          \* :120-122
        h == w.ncb + 1
    IN IF c.node = NoEl \/ props.skip THEN w
       ELSE PutCell(Observe(w, c.node, 1, [self |-> self, el |-> c.node, id |-> 1, once |-> TriggerOnce]),
                    self, [c EXCEPT !.last = last, !.cb = h])

\* handleChange(inView, entry), :161-183
RunCb(w, item, inView) ==
    LET self == item.rec.self
        c == Cell(w, self)
        ignore == c.last = Und /\ ~inView                                  \* :166
        w1 == PutCell(w, self, [c EXCEPT !.last = Str(inView)])
        w2 == IF ignore \/ ~(inView /\ TriggerOnce) THEN w1 ELSE Unobs(w1, self)   \* :170-173
    IN IF ignore THEN [w |-> w1, ups |-> <<>>]               \* lastInView was set before the check
       ELSE [w |-> Told(w2, self, inView), ups |-> <<Set(self, "inView", inView)>>]

Act(type, action, ctx, w) ==
    IF action[1] = "task"
    THEN IF action[2] = "compute"
         THEN LET w2 == Compute(w) IN Result([w2 EXCEPT !.ask = FALSE], <<>>, EntryTasks(w, w2))
         ELSE LET r == Deliver(w, RunCb) IN Result(r.w, r.ups, <<>>)
    ELSE IF type = "InView"
    THEN CASE action = <<"setup", "node">> ->                              \* handleNode(node), :145-159, mount
                LET c == Cell(w, ctx.self)
                    w1 == PutCell(w, ctx.self, [c EXCEPT !.node = ctx.props.el])
                    w2 == ObserveNode(w1, ctx.self, ctx.props)
                IN Finish(w2, <<>>)
           [] action = <<"cleanup", "node">> ->                            \* handleNode(null)
                LET c == Cell(w, ctx.self)
                    w1 == IF c.node = NoEl THEN w ELSE Unobs(w, ctx.self)
                    c1 == Cell(w1, ctx.self)
                    reset == c.node # NoEl /\ ~TriggerOnce /\ ~ctx.props.skip      \* :150
                    w2 == IF reset THEN PutCell(w1, ctx.self, [c1 EXCEPT !.last = InitialInView]) ELSE w1
                    w3 == PutCell(w2, ctx.self, [Cell(w2, ctx.self) EXCEPT !.node = NoEl])
                IN Result(w3, IF reset THEN <<Set(ctx.self, "inView", InitialInView = "true")>> ELSE <<>>, <<>>)
           [] action = <<"componentDidMount">> ->                          \* :82-85
                LET w1 == Unobs(w, ctx.self)
                    w2 == ObserveNode(w1, ctx.self, ctx.props)
                IN Finish(w2, <<>>)
           [] action[1] = "componentDidUpdate" ->                          \* :87-102
                LET prev == action[2]
                    changed == (prev.tid # ctx.props.tid /\ ~FixCompare) \/ prev.skip # ctx.props.skip
                    w1 == Unobs(w, ctx.self)
                    w2 == ObserveNode(w1, ctx.self, ctx.props)
                IN IF ~changed THEN Nothing(w)
                   ELSE Finish(w2, <<>>)
           [] action = <<"componentWillUnmount">> ->                       \* :104-106
                Nothing(Unobs(w, ctx.self))
           [] OTHER -> Nothing(w)
    ELSE IF w.n >= MaxEvents THEN Nothing(w)      \* the render that hides the buttons may not have happened yet
    ELSE LET bump == [w EXCEPT !.n = @ + 1]
         IN CASE action = <<"event", "rerender">> ->
                    Result(bump, <<Set(ctx.self, "tick", ctx.state.tick + 1)>>, <<>>)
              [] action = <<"event", "skip">> ->
                    Result(bump, <<Set(ctx.self, "skip", ~ctx.state.skip)>>, <<>>)
              [] action = <<"event", "toggle">> ->
                    Result(bump, <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
              [] action = <<"event", "scroll">> ->
                    Finish(Scroll(bump, "A"), <<>>)

(***************************************************************************)
(* What must hold                                                           *)
(***************************************************************************)
Settled == Quiescent /\ tasks = <<>>
SelfOf(p) == [path |-> p, gen |-> tree[p].gen]
Views == Instances("InView")

\* onChange is called "whenever the state changes": never twice in a row with the same value.
NoRepeatedOnChange == \A p \in Views : ~CallsOf(world, SelfOf(p)).dup

\* triggerOnce: onChange(true) is called once.
FiresOnce == TriggerOnce => \A p \in Views : Seen(world, SelfOf(p)) <= 1

\* The children are given what the page shows (after triggerOnce: that it was in view).
ShowsWhatIsInView ==
    Settled =>
        \A p \in Views :
            ~PropsOf(p).skip =>
                StateOf(p).inView = (world.vis[PropsOf(p).el] \/ (TriggerOnce /\ Seen(world, SelfOf(p)) > 0))

NoLeak ==
    Quiescent => \A h \in DOMAIN world.cbs : \E p \in Views : SelfOf(p) = world.cbs[h].self

Small == Bounded(3, 6)

Brief ==
    [views |-> {<<tree[p].state.inView, tree[p].el.props.tid, tree[p].el.props.skip>> : p \in Views},
     app |-> {tree[p].state : p \in Instances("Parent")},
     vis |-> world.vis, n |-> world.n,
     observers |-> [i \in Ids |-> IF world.map[i].io = 0 THEN "none" ELSE world.map[i].els],
     queued |-> [k \in DOMAIN world.q |-> <<world.q[k].el, world.q[k].vis>>],
     told |-> [s \in DOMAIN world.calls |-> <<world.calls[s].t, world.calls[s].last, world.calls[s].dup>>]]
=============================================================================

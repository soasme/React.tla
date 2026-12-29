------------------------------ MODULE UseInView ------------------------------
(***************************************************************************)
(* useInView of react-intersection-observer 11.0.1, with the ref callback   *)
(* of useIntersectionObserverRef that it is built on (the same one         *)
(* useOnInView uses), over the shared observers of observe.ts.             *)
(*                                                                         *)
(*   function Hook({ el, thr, skip }) {                                    *)
(*     const { ref, inView } = useInView({ threshold: thr, skip,           *)
(*                                         triggerOnce, initialInView,     *)
(*                                         onChange });                    *)
(*     return <div ref={ref} />;                                           *)
(*   }                                                                     *)
(*                                                                         *)
(* Source: src/useInView.tsx and src/useIntersectionObserverRef.ts at      *)
(* v11.0.1 (aa231b3a23ec000db0edb434693f9661ff422970). Line numbers in     *)
(* comments are those of that tag. No code is copied.                      *)
(*                                                                         *)
(* The page: <App> renders <Hook el="A"> and, once the app asks for it,    *)
(* <Hook el="B">, with the same options. The options change as the app     *)
(* sees fit (thr: 1 <-> 2, which is rootMargin or threshold; skip).        *)
(* Each Hook has its element; hooks with the same thr share one observer.  *)
(***************************************************************************)
EXTENDS ObserveLib

CONSTANTS
    TriggerOnce,     \* triggerOnce of every hook
    InitialInView,   \* initialInView: "true", "false", or Und (not given)
    FixOnce,         \* a hook that has fired for triggerOnce does not observe the same element again
    FixRepeat,       \* a callback whose value is the one the hook already has is ignored
    SharedEl         \* <Hook el="B"> observes element "A" too (two subscribers to one element)

Is19 == ReactMajor >= 19

App == Element("App", NoProps)
World == World0

Ref(deps) == IF Is19 THEN RefCallbackWithCleanup("ref", deps) ELSE RefCallback("ref", deps)

View(type, props, state, w) ==
    IF type = "Hook"
    THEN Output(<<Host(Ref(<<props.thr, props.skip>>), <<>>)>>,
                \* useIsomorphicLayoutEffect without dependencies, useInView.tsx:118-125
                <<EveryRender(LayoutEffect("reset", <<>>))>>,
                {})
    ELSE Output(<<IF state.a THEN KeyedElement("Hook", "A", [el |-> "A", thr |-> state.thr, skip |-> state.skip])
                  ELSE Hole,
                  IF state.b THEN KeyedElement("Hook", "B", [el |-> IF SharedEl THEN "A" ELSE "B", thr |-> state.thr, skip |-> state.skip])
                  ELSE Hole>>,
                <<>>,
                IF w.n >= MaxEvents THEN {}
                ELSE {"thr", "skip", "toggleA", "toggleB", "scrollA", "scrollB"})

Hooks(type, props) ==
    IF type = "Hook" THEN [inView |-> InitialInView = "true"]    \* useState({ inView: !!initialInView })
    ELSE [a |-> TRUE, b |-> FALSE, thr |-> 1, skip |-> FALSE]

(***************************************************************************)
(* What the hook keeps in refs. A new instance starts from Cell0.          *)
(***************************************************************************)
Cell0 == [ last |-> InitialInView,                           \* lastInViewRef
           rs   |-> [node |-> NoEl, reset |-> FALSE],        \* refState
           obs  |-> [node |-> NoEl, stop |-> NoH, owner |-> NoOwner, done |-> NoEl],  \* observerStateRef (done: only for FixOnce)
           ret  |-> NoH ]                                   \* what the ref callback returned (React 19)

Cell(w, self) == IF self \in DOMAIN w.hk THEN w.hk[self] ELSE Cell0
PutCell(w, self, c) == [w EXCEPT !.hk = Put(@, self, c)]

\* stopObserving(): destroyObserver(), and forget the node if this is still the current observation. (useIntersectionObserverRef.ts:99-106)
StopObs(w, self, h) ==
    LET w1 == Unobserve(w, h)
        c == Cell(w1, self)
    IN IF c.obs.stop = h THEN PutCell(w1, self, [c EXCEPT !.obs.node = NoEl, !.obs.stop = NoH]) ELSE w1

(***************************************************************************)
(* setRef of useIntersectionObserverRef, useIntersectionObserverRef.ts:71-133.  *)
(* Returns the world and what it returns (the stop function, React 19).     *)
(***************************************************************************)
ObsSetRef(w, self, props, el) ==
    LET c == Cell(w, self)
        s == c.obs
        ident == <<props.thr, props.skip>>          \* which setRef this is: the useCallback's dependencies
        \* observerState.stop = undefined; cleanup?.()   (useIntersectionObserverRef.ts:83-85)
        w1 == IF s.stop = NoH THEN w
              ELSE PutCell(Unobserve(w, s.stop), self, [c EXCEPT !.obs.stop = NoH])
        c1 == Cell(w1, self)
        h == w1.ncb + 1
        again == FixOnce /\ el # NoEl /\ s.done = el     \* the fix: this element already fired
    IN CASE el = NoEl /\ s.owner # ident ->                         \* useIntersectionObserverRef.ts:74-76
              [w |-> w, ret |-> NoH]
         [] el = s.node ->                                          \* :78-81
              [w |-> PutCell(w, self, [c EXCEPT !.obs.owner = ident]),
               ret |-> IF Is19 THEN s.stop ELSE NoH]
         [] el = NoEl \/ props.skip \/ again ->                     \* :87-91
              [w |-> PutCell(w1, self, [c1 EXCEPT !.obs.node = NoEl,
                                                  !.obs.owner = IF el # NoEl THEN ident ELSE NoOwner]),
               ret |-> NoH]
         [] OTHER ->                                                \* :93-133
              LET w2 == Observe(w1, el, props.thr, [self |-> self, el |-> el, id |-> props.thr, once |-> TriggerOnce])
              IN [w |-> PutCell(w2, self, [c1 EXCEPT !.obs = [node |-> el, stop |-> h, owner |-> ident, done |-> s.done]]),
                  ret |-> IF Is19 THEN h ELSE NoH]

(***************************************************************************)
(* setRef of useInView, useInView.tsx:94-116.                               *)
(***************************************************************************)
IVSetRef(w, self, props, node) ==
    LET c == Cell(w, self)
        rs == IF node # NoEl THEN [node |-> node, reset |-> FALSE]
              ELSE IF c.rs.node # NoEl THEN [node |-> NoEl, reset |-> TRUE]
              ELSE c.rs
        r == ObsSetRef(PutCell(w, self, [c EXCEPT !.rs = rs]), self, props, node)
        c2 == Cell(r.w, self)
    IN [w |-> PutCell(r.w, self, [c2 EXCEPT !.ret = r.ret]), ret |-> r.ret]

\* The function setRef returns in React 19, useInView.tsx:107-113, called when the element goes away.
IVCleanup(w, self, el) ==
    LET c == Cell(w, self)
        w1 == StopObs(w, self, c.ret)
        c1 == Cell(w1, self)
    IN IF c1.rs.node = el THEN PutCell(w1, self, [c1 EXCEPT !.rs = [node |-> NoEl, reset |-> TRUE]]) ELSE w1

(***************************************************************************)
(* What one callback of observe() does when the observer reports.          *)
(* useIntersectionObserverRef.ts:111-119 and useInView.tsx:64-75.         *)
(***************************************************************************)
RunCb(w, item, inView) ==
    LET rec == item.rec
        self == rec.self
        c == Cell(w, self)
        ignore == (c.last = Und /\ ~inView)                          \* useInView.tsx:69
                  \/ (FixRepeat /\ c.last = Str(inView))
        w1 == PutCell(w, self, [c EXCEPT !.last = Str(inView)])          \* :66
        w2 == IF ignore THEN w1 ELSE Told(w1, self, inView)         \* onChange(inView, entry), :74
        \* if (triggerOnce && inView) stopObserving()
        w3 == IF rec.once /\ inView
              THEN LET w4 == StopObs(w2, self, item.h)
                       c4 == Cell(w4, self)
                   IN PutCell(w4, self, [c4 EXCEPT !.obs.done = rec.el])
              ELSE w2
    IN [w |-> w3, ups |-> IF ignore THEN <<>> ELSE <<Set(self, "inView", inView)>>]   \* setState({ inView, entry }), :73



Act(type, action, ctx, w) ==
    IF action[1] = "task"
    THEN IF action[2] = "compute"
         THEN LET w2 == Compute(w) IN Result([w2 EXCEPT !.ask = FALSE], <<>>, EntryTasks(w, w2))
         ELSE LET r == Deliver(w, RunCb) IN Result(r.w, r.ups, <<>>)
    ELSE IF type = "Hook"
    THEN CASE action = <<"setup", "ref">> ->
                LET r == IVSetRef(w, ctx.self, ctx.props, ctx.props.el)
                IN Finish(r.w, <<>>)
           [] action = <<"cleanup", "ref">> ->
                IF Is19 /\ Cell(w, ctx.self).ret # NoH
                THEN Nothing(IVCleanup(w, ctx.self, ctx.props.el))
                ELSE LET r == IVSetRef(w, ctx.self, ctx.props, NoEl) IN Nothing(r.w)
           [] action = <<"setup", "reset">> ->                       \* useInView.tsx:118-125
                LET c == Cell(w, ctx.self)
                IN IF ~c.rs.reset THEN Nothing(w)
                   ELSE LET w1 == PutCell(w, ctx.self, [c EXCEPT !.rs.reset = FALSE])
                        IN IF TriggerOnce \/ ctx.props.skip THEN Nothing(w1)
                           ELSE Result(PutCell(w1, ctx.self, [Cell(w1, ctx.self) EXCEPT !.last = InitialInView]),
                                       <<Set(ctx.self, "inView", InitialInView = "true")>>, <<>>)
           [] OTHER -> Nothing(w)
    ELSE IF w.n >= MaxEvents THEN Nothing(w)      \* the render that hides the buttons may not have happened yet
    ELSE LET bump == [w EXCEPT !.n = @ + 1]
         IN CASE action = <<"event", "thr">> ->
                    Result(bump, <<Set(ctx.self, "thr", 3 - ctx.state.thr)>>, <<>>)
              [] action = <<"event", "skip">> ->
                    Result(bump, <<Set(ctx.self, "skip", ~ctx.state.skip)>>, <<>>)
              [] action = <<"event", "toggleA">> ->
                    Result(bump, <<Set(ctx.self, "a", ~ctx.state.a)>>, <<>>)
              [] action = <<"event", "toggleB">> ->
                    Result(bump, <<Set(ctx.self, "b", ~ctx.state.b)>>, <<>>)
              [] action = <<"event", "scrollA">> ->
                    Finish(Scroll(bump, "A"), <<>>)
              [] action = <<"event", "scrollB">> ->
                    Finish(Scroll(bump, "B"), <<>>)

(***************************************************************************)
(* What must hold                                                           *)
(***************************************************************************)
Settled == Quiescent /\ tasks = <<>>
SelfOf(p) == [path |-> p, gen |-> tree[p].gen]
Told_(p) == Seen(world, SelfOf(p))
Hooks_ == Instances("Hook")

\* After the browser has said all it has to say, a hook that is not skipped shows what the page does,
\* or, with triggerOnce, that it was in view (the hook stopped observing because of it).
ShowsWhatIsInView ==
    Settled =>
        \A p \in Hooks_ :
            ~PropsOf(p).skip =>
                StateOf(p).inView = (world.vis[PropsOf(p).el] \/ (TriggerOnce /\ Cell(world, SelfOf(p)).obs.done # NoEl))

\* triggerOnce: onChange(true) is called once.
FiresOnce ==
    TriggerOnce =>
        \A p \in Hooks_ : Told_(p) <= 1

\* onChange, "whenever the in view state changes", is not called with the value it was last called with.
NoRepeatedOnChange ==
    \A p \in Hooks_ : ~CallsOf(world, SelfOf(p)).dup

\* Every callback in observerMap belongs to a hook that is on the page, and
\* observerMap has an observer only while it has a callback.
NoLeak ==
    Quiescent =>
        \A h \in DOMAIN world.cbs :
            \E p \in Hooks_ : SelfOf(p) = world.cbs[h].self

Small == Bounded(3, 6)

Brief ==
    [hooks |-> {<<tree[p].el.props.el, tree[p].state.inView, tree[p].el.props.thr, tree[p].el.props.skip>> : p \in Hooks_},
     app |-> {tree[p].state : p \in Instances("App")},
     vis |-> world.vis, n |-> world.n,
     observers |-> [i \in Ids |-> IF world.map[i].io = 0 THEN "none" ELSE world.map[i].els],
     cbs |-> [h \in DOMAIN world.cbs |-> <<world.cbs[h].el, world.cbs[h].id>>],
     queued |-> [k \in DOMAIN world.q |-> <<world.q[k].el, world.q[k].vis>>],
     told |-> [s \in DOMAIN world.calls |-> <<world.calls[s].t, world.calls[s].last, world.calls[s].dup>>]]
=============================================================================

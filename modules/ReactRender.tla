---------------------------- MODULE ReactRender -----------------------------
(***************************************************************************)
(* Internal to React: the render phase. From the committed tree, the       *)
(* queued updates and the lanes to render, the next tree.                  *)
(***************************************************************************)
EXTENDS ReactElements, TLC

CONSTANTS ReactMajor, StrictMode, Trace,
          Render(_, _, _, _), InitState(_, _), Apply(_, _, _)

VARIABLES tree, gens

Queue == INSTANCE ReactQueue

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

AddWait(waits, name, arg) ==
    Put(waits, name, (IF name \in DOMAIN waits THEN waits[name] ELSE {}) \cup {arg})

MergeWaits(a, b) ==
    [k \in DOMAIN a \cup DOMAIN b |->
        (IF k \in DOMAIN a THEN a[k] ELSE {})
        \cup (IF k \in DOMAIN b THEN b[k] ELSE {})]

RECURSIVE FoldSeq(_, _, _)
FoldSeq(Op(_, _), acc, s) ==
    IF s = <<>> THEN acc ELSE FoldSeq(Op, Op(acc, Head(s)), Tail(s))

Trail(s, entry) == IF Trace THEN Append(s, entry) ELSE s

Root == <<[k |-> NoKey, i |-> 1]>>

----------------------------------------------------------------------------
(* A path is a sequence of segments, one per level: the key, or the        *)
(* position. Positions of fallback children are negative. So is the i of a  *)
(* keyed one: a fallback and its content may use the same key.             *)
Segment(element, i) ==
    IF element.key = NoKey THEN [k |-> NoKey, i |-> i]
    ELSE [k |-> element.key, i |-> IF i < 0 THEN -1 ELSE 0]

\* No two of these siblings have one key.
UniqueKeys(elements) ==
    \A i \in DOMAIN elements : \A j \in 1..(i - 1) :
        elements[i].key = NoKey \/ elements[i].key # elements[j].key

ChildPath(path, element, i) == Append(path, Segment(element, i))

Below(path, p) == Len(p) > Len(path) /\ SubSeq(p, 1, Len(path)) = path

\* The committed instance that an element at a path updates, if any. What
\* was below a boundary that caught is not updated: it is removed.
Matches(acc, path, element) ==
    /\ \A f \in acc.failed : Len(path) <= Len(f) \/ SubSeq(path, 1, Len(f)) # f
    /\ path \in DOMAIN tree
    /\ tree[path].type = element.type
    \* The providers of two contexts are two types.
    /\ element.type = "$provider" => tree[path].el.props.context = element.props.context

NewNode(element, gen) ==
    [type |-> element.type, key |-> element.key, gen |-> gen, el |-> element,
     state |-> EmptyFn, base |-> EmptyFn, deps |-> EmptyFn, q |-> <<>>, opt |-> <<>>, kids |-> <<>>,
     fx |-> <<>>, events |-> {}, eventFn |-> <<>>, hidden |-> FALSE, fresh |-> TRUE,
     \* The stores that a StoreSubscription has subscribed to.
     subs |-> {},
     \* The lanes of the updates that changed nothing when they were made and
     \* that React has still in the queue: see Enqueue.
     stale |-> {},
     \* alt: the other fiber may hold lanes. A render that changed state sets it and
     \* a clone by the parent clears it: see Component.
     reattach |-> FALSE, alt |-> FALSE, showing |-> "content",
     content |-> <<>>, fallback |-> <<>>, waits |-> EmptyFn,
     parent |-> NoInstance, root |-> NoInstance,
     \* Activity. off: hidden by one, with no effects set up. back: shown by
     \* this render. owed: what its hidden subtree has still to render. last:
     \* the ctx of the latest render of a component under one.
     off |-> FALSE, back |-> FALSE, owed |-> "", last |-> EmptyFn,
     \* Server rendering and selective hydration for $suspense.
     \* ssr: "" (hydrated/client), "ready" (<!--$-->), "aborted" (<!--$!-->),
     \*      "streaming" (<!--$?-->).
     ssr |-> "", ssrTree |-> EmptyFn, ssrTried |-> FALSE, ssrLane |-> ""]

(* The walk carries: the new nodes, the mount counts, what was rendered,   *)
(* whether something suspended or the whole render has to be dropped, and  *)
(* what React 19 renders after the commit (prerender).                     *)
(* world is what the render reads. With a cut, the world changes after the *)
(* component at cut.at rendered; order lists what rendered, and mark is    *)
(* how long the log was at the cut.                                        *)
EmptyWalk(world, refs, tasks, settled, eventListeners, cut, retry) ==
    [nodes |-> EmptyFn, gens |-> gens, log |-> <<>>, pre |-> <<>>, prerenders |-> <<>>,
     susp |-> FALSE, waits |-> EmptyFn, retry |-> retry, abort |-> FALSE, env |-> EmptyFn,
     parent |-> NoInstance, root |-> NoInstance,
     world |-> world, refs |-> refs, tasks |-> tasks, settled |-> settled,
     eventListeners |-> eventListeners, cut |-> cut, stopped |-> FALSE,
     order |-> <<>>, mark |-> 0,
     \* err: a component threw and nothing has caught it yet. errored: one
     \* threw at all. failed: the boundaries that are rendering fallbacks.
     err |-> FALSE, errored |-> FALSE, failed |-> {},
     \* server: a render to HTML. snapshot: the world external stores give,
     \* which while hydrating is the server's.
     server |-> FALSE, snapshot |-> world,
     \* What hydration adds: the log before the render, and a mismatch.
     before |-> <<>>, mismatch |-> FALSE,
     \* Selective hydration and streaming SSR.
     hydrating |-> FALSE, serverNodes |-> EmptyFn, streaming |-> FALSE,
     hydrate |-> {}, recovered |-> {}, noReplay |-> {}, hydrateFirst |-> {},
     ssrLane |-> "", delay |-> FALSE,
     \* Below an Activity, and below one that is hidden.
     under |-> FALSE, off |-> FALSE,
     \* What the component being rendered has of its props: see Component.
     same |-> {}]

EnvOf(acc) ==
    [world |-> acc.world, snapshot |-> acc.snapshot, refs |-> acc.refs,
     tasks |-> acc.tasks, settled |-> acc.settled, eventListeners |-> acc.eventListeners]

WithEnv(acc, env) ==
    [acc EXCEPT !.world = env.world, !.snapshot = env.snapshot, !.refs = env.refs,
                !.tasks = env.tasks, !.settled = env.settled,
                !.eventListeners = env.eventListeners]

NoCut == [at |-> <<>>, stop |-> FALSE]

Done(acc, path) ==
    LET a == [acc EXCEPT !.order = Append(@, path)]
    IN IF path # a.cut.at THEN a
       ELSE IF a.cut.stop THEN [a EXCEPT !.stopped = TRUE, !.mark = Len(a.log)]
       ELSE [a EXCEPT !.world = a.cut.world, !.snapshot = a.cut.world,
                      !.refs = a.cut.refs, !.tasks = a.cut.tasks,
                      !.settled = a.cut.settled,
                      !.eventListeners = a.cut.eventListeners,
                      !.mark = Len(a.log)]

Rendered(element) == [e |-> "render", c |-> element.type, k |-> element.key]

\* Tell each DOM element which component rendered it.
RECURSIVE Owned(_, _)
Owned(element, owner) ==
    LET all(es) == [i \in DOMAIN es |-> Owned(es[i], owner)]
        below == [element EXCEPT !.children = all(@), !.fallback = all(@)]
    IN IF element.type = "$form" THEN [below EXCEPT !.props = @ @@ owner]
       ELSE IF "$ref" \in DOMAIN element.props
       THEN [below EXCEPT !.props =
                ("ref" :> [self |-> owner.ctx.self, name |-> element.props["$ref"]])
                @@ RestrictRecord(@, DOMAIN @ \ {"$ref"})]
       ELSE IF element.type # "$host" THEN below
       ELSE IF Assert(ReactMajor >= 19 \/ element.props.ref.tag # "ref+cleanup",
                      "RefCallbackWithCleanup needs ReactMajor = 19: React 18 ignores the cleanup a ref callback returns")
            THEN [below EXCEPT !.props = [ref |-> @.ref] @@ owner]
            ELSE below

\* An element that a prop holds is the object the render of its owner made: it
\* is told from an equal one that another component writes by the path of the
\* component that made it. One that a component got from its own props keeps its
\* owner, as it does through two wrappers.
RECURSIVE Made(_, _)
RECURSIVE Stamp(_, _, _)
Made(path, element) ==
    LET all(es) == [i \in DOMAIN es |-> Made(path, es[i])]
        props == element.props
    IN [element EXCEPT !.children = all(@), !.fallback = all(@),
                       !.props = Stamp(path, props, {f \in DOMAIN props : IsElement(props[f])})]

\* props with the elements of these fields told by their owner.
Stamp(path, props, fields) ==
    IF fields = {} THEN props
    ELSE LET f == CHOOSE x \in fields : TRUE
             v == props[f]
         IN Stamp(path, [props EXCEPT ![f] = IF v.owner # Unowned THEN v
                                             ELSE [Made(path, v) EXCEPT !.owner = path]],
                  fields \ {f})

\* The effects of a render: go marks those that commit has to run.
Effects(old, effects, ctx) ==
    [n \in 1..Len(effects) |->
        LET e == effects[n]
            run == old.fresh \/ e.always \/ e.deps # old.fx[n].deps
        IN [kind |-> e.kind, tag |-> e.tag, id |-> e.id, deps |-> e.deps, go |-> run,
            ctx |-> IF run THEN ctx ELSE old.fx[n].ctx,
            old |-> IF old.fresh THEN ctx ELSE old.fx[n].ctx,
            oldDeps |-> IF old.fresh THEN e.deps ELSE old.fx[n].deps]]

Quiet(fx) == [n \in DOMAIN fx |-> [fx[n] EXCEPT !.go = FALSE]]
\* Under a hidden Activity an insertion effect still runs, and effect events
\* still take the closure of each render.
Disconnected(fx) ==
    [n \in DOMAIN fx |->
        IF fx[n].kind \in {"insertion", "event"} THEN fx[n] ELSE [fx[n] EXCEPT !.go = FALSE]]

(* The hooks a render works out, added one by one to the queued state.     *)
(* old is the committed instance, env the values of the providers above;   *)
(* run is which memos were computed.                                       *)
Read(env, h) ==
    IF /\ h.context = "$formStatus"
       /\ ~Assert(ReactMajor >= 19,
                  "UseFormStatus needs ReactMajor = 19: React 18 has no useFormStatus")
    THEN h.default
    ELSE IF h.context \in DOMAIN env THEN env[h.context] ELSE h.default

(* React builds a new status object for every submit, so its readers render *)
(* again although pending stays TRUE. data numbers the submit; the hook's   *)
(* value is pending, and data is remembered beside the memo deps.           *)
Status(h) == h.context = "$formStatus"
Value(env, h) == IF Status(h) THEN Read(env, h).pending ELSE Read(env, h)
Moved(env, h, old) ==
    \/ Value(env, h) # old.state[h.name]
    \/ Status(h) /\ Read(env, h).data # old.deps[h.name]

Field(state, props, name) == IF name \in DOMAIN state THEN state[name] ELSE props[name]

(* at holds what the render sees: env, world, lanes and the optimistic     *)
(* updates in force. In acc, run is the                                    *)
(* memos computed, and behind is whether a deferred value lags.            *)
SnapshotArg(h, self, props, refs, inRender) ==
    IF "refs" \in DOMAIN h
    THEN [self |-> self, props |-> props,
          refs |-> IF self \in DOMAIN refs THEN refs[self] ELSE EmptyFn,
          inRender |-> inRender]
    ELSE IF "perInstance" \in DOMAIN h
    THEN [self |-> self, props |-> props]
    ELSE props

RECURSIVE Derive(_, _, _, _, _)
Derive(hooks, props, old, at, acc) ==
    IF hooks = <<>> THEN acc
    ELSE LET h == Head(hooks)
             put(value) == [acc EXCEPT !.state = (h.name :> value) @@ @]
             next ==
                CASE h.kind = "store" ->
                       put(Apply(h.name, at.world,
                                 SnapshotArg(h, at.self, props, at.refs, TRUE)))
                  [] h.kind = "world" ->
                       put(Apply(h.name, at.liveWorld,
                                 SnapshotArg(h, at.self, props, at.refs, TRUE)))
                  [] h.kind = "self" ->
                       put(at.self)
                  [] h.kind = "context" ->
                       IF Status(h)
                       THEN [put(Value(at.env, h)) EXCEPT
                                !.deps = (h.name :> Read(at.env, h).data) @@ @]
                       ELSE put(Read(at.env, h))
                  [] h.kind = "id" ->
                       put(IF old.fresh
                           THEN [useId |-> <<at.self.path, at.self.gen, h.name>>]
                           ELSE old.state[h.name])
                  [] h.kind = "optimistic" ->
                       IF Assert(ReactMajor >= 19,
                             "UseOptimistic needs ReactMajor = 19: React 18 has no useOptimistic")
                       THEN put(FoldSeq(LAMBDA v, u :
                                    IF u.hook = h.name THEN Apply(u.arg[1], v, u.arg[2]) ELSE v,
                                    Field(acc.state, props, h.of), at.opt))
                       ELSE acc
                  [] h.kind = "deferred" ->
                       IF h.initial # <<>>
                          /\ Assert(ReactMajor >= 19,
                               "UseDeferredValueFrom needs ReactMajor = 19: React 18 has no initialValue")
                          /\ old.fresh
                       THEN [put(h.initial[1]) EXCEPT
                                !.behind = @ \/ h.initial[1] # Field(acc.state, props, h.of)]
                       ELSE LET new == Field(acc.state, props, h.of)
                                value == IF old.fresh \/ "transition" \in at.lanes THEN new
                                         ELSE old.state[h.name]
                            IN [put(value) EXCEPT !.behind = @ \/ value # new]
                  [] h.kind = "memo" ->
                       LET deps == [i \in 1..Len(h.deps) |-> Field(acc.state, props, h.deps[i])]
                           run == h.name \notin DOMAIN old.deps \/ deps # old.deps[h.name]
                           value == IF run THEN Apply(h.name, acc.state, props)
                                    ELSE old.state[h.name]
                       IN [put(value) EXCEPT
                              !.deps = (h.name :> deps) @@ @,
                              !.run = IF run THEN Append(@, h.name) ELSE @]
         IN Derive(Tail(hooks), props, old, at, next)

\* The render a dropped update asks for once another render has skipped it.
Missed(self, lane) ==
    [to |-> self, hook |-> "$stale", fn |-> "$force", arg |-> 0,
     trans |-> lane = "transition", lane |-> lane]

\* The render a lagging deferred value asks for.
CatchUp(self) ==
    [to |-> self, hook |-> "$deferred", fn |-> "$force", arg |-> 0, trans |-> TRUE,
     lane |-> "transition"]

(* The log of one render of a component. StrictMode calls it twice; React  *)
(* 18 computes the memos in each call, React 19 computes each twice in the *)
(* first call and reuses it in the second.                                 *)
CallLog(element, memos, strict) ==
    LET call == <<Rendered(element)>>
        ran(times) == [i \in 1..(Len(memos) * times) |->
                          [e |-> "memo", c |-> element.type, k |-> element.key,
                           id |-> memos[(i + times - 1) \div times]]]
    IN IF ~strict THEN call \o ran(1)
       ELSE IF ReactMajor = 18 THEN call \o ran(1) \o call \o ran(1)
       ELSE call \o ran(2) \o call

RenderLog(acc, element, memos) ==
    [acc EXCEPT !.log =
        IF Trace THEN @ \o CallLog(element, memos, StrictMode /\ ~acc.server)
        ELSE @]

RECURSIVE Walk(_, _, _, _, _, _)
RECURSIVE Children(_, _, _, _, _, _, _)
RECURSIVE Bail(_, _, _, _)
RECURSIVE Hide(_, _)

\* The element with the value of each of its fresh props: the committed
\* instance's, or the other one if the element is new; 0 on a mount.
Identified(acc, path, element, new) ==
    IF "$fresh" \notin DOMAIN element.props THEN element
    ELSE LET names == element.props["$fresh"]
             old == IF Matches(acc, path, element) THEN tree[path].el.props ELSE NoProps
             bit(f) == IF f \notin DOMAIN old THEN 0 ELSE IF new THEN 1 - old[f] ELSE old[f]
         IN [element EXCEPT !.props =
                [f \in names |-> bit(f)]
                @@ RestrictRecord(@, DOMAIN @ \ {"$fresh"})]

\* The elements that props hold.
Elements(props) == {props[f] : f \in {g \in DOMAIN props : IsElement(props[g])}}

(* The elements of a node's children, rendered in order. With stop, as    *)
(* React 19 does under Suspense, siblings after a suspended one wait.      *)
(* An element is new if forced, unless it is a prop of the component that  *)
(* renders it: the object its owner made, which React does not render      *)
(* again if the owner did not.                                             *)
Children(acc, path, elements, forced, lanes, sign, stop) ==
    LET Step(a, i) ==
            IF \/ elements[i].type = "$hole" \/ a.abort \/ a.stopped \/ (stop /\ a.susp)
               \* React 19 does not render the siblings of one that threw or paused for hydration.
               \/ (ReactMajor >= 19 /\ (a.err \/ a.hydrateFirst # {})) THEN a
            ELSE LET at == ChildPath(path, elements[i], sign * i)
                     new == forced /\ elements[i] \notin a.same
                 IN Walk(a, at, Identified(a, at, elements[i], new), new, lanes, stop)
    IN IF /\ ~UniqueKeys(elements)
          /\ Assert(FALSE, "Two siblings have the same key: React does not support that, and it is not modelled. Give each child its own key")
       THEN acc
       ELSE FoldSeq(Step, acc, [i \in 1..Len(elements) |-> i])

ChildPaths(acc, path, elements, sign) ==
    SelectSeq([i \in 1..Len(elements) |->
                  IF elements[i].type = "$hole" THEN <<>>
                  ELSE ChildPath(path, elements[i], sign * i)],
              LAMBDA c : c # <<>> /\ c \in DOMAIN acc.nodes)

\* Instances that did not render: keep them, and look below for updates.
Bail(acc, path, lanes, stop) ==
    IF acc.stopped THEN acc ELSE Walk(acc, path, tree[path].el, FALSE, lanes, stop)

\* A committed subtree that Suspense hides keeps its state and its queues.
Hide(acc, path) ==
    LET node == [tree[path] EXCEPT !.hidden = TRUE, !.reattach = FALSE,
                                   !.fx = Quiet(@), !.fresh = FALSE]
    IN FoldSeq(Hide, [acc EXCEPT !.nodes = Put(@, path, node)], tree[path].kids)

MaxReRenders == 25

ValidRerender(updates, class, self, stateKeys) ==
    /\ Assert(~class,
              "Rerender is for a function component: use getDerivedStateFromProps for a class")
    /\ Assert(updates # <<>>, "Rerender needs at least one update")
    /\ \A i \in DOMAIN updates :
           LET u == updates[i]
           IN /\ Assert(u.fn \notin {"$ref", "$optimistic", "$invoke", "$force"},
                        "Rerender only accepts Set, Update, or Reduce")
              /\ Assert(u.to = Self \/ u.to = self,
                        "Cannot update another component while rendering")
              /\ Assert(~u.trans,
                        "Rerender updates cannot be wrapped in Transition")
              /\ Assert("callback" \notin DOMAIN u,
                        "WithCallback is for a class component: useState has no callback")
              /\ Assert(u.hook \in stateKeys,
                        "Rerender hook must be a state hook of this component")

PassLog(element, memos, doubleMemos) ==
    LET times == IF doubleMemos THEN 2 ELSE 1
    IN <<Rendered(element)>> \o
       [i \in 1..(Len(memos) * times) |->
           [e |-> "memo", c |-> element.type, k |-> element.key,
            id |-> memos[(i + times - 1) \div times]]]

RefsOf(refs, self) == IF self \in DOMAIN refs THEN refs[self] ELSE EmptyFn

WriteRef(refs, u) == Put(refs, u.to, Put(RefsOf(refs, u.to), u.hook, u.arg))

DropUncommittedRefs(refs, baseRefs, path) ==
    IF DOMAIN refs \subseteq DOMAIN baseRefs THEN refs
    ELSE RestrictRecord(refs,
             {s \in DOMAIN refs :
                 \/ s \in DOMAIN baseRefs
                 \/ ~Below(path, s.path)
                 \/ (s.path \in DOMAIN tree /\ tree[s.path].gen = s.gen)})

RenderCancelled(t, cancel) ==
    \E c \in cancel : /\ c.name = t.name /\ c.action = t.action
                      /\ c.pending = t.pending /\ c.arg = t.arg

RenderCancelledByName(t, result) ==
    "cancelNames" \in DOMAIN result /\ ~t.action /\ t.name \in result.cancelNames

RenderCancelTasks(ts, self, result) ==
    IF result.cancel = {} /\ "cancelNames" \notin DOMAIN result THEN ts
    ELSE LET Hit(t) == ~IsMessage(t) /\ t.ctx.self = self
                       /\ (\/ RenderCancelled(t, result.cancel)
                           \/ RenderCancelledByName(t, result))
             kept == SelectSeq(ts, LAMBDA t : ~(Hit(t) /\ (~IsShared(t) \/ IsTimer(t))))
         IN [i \in DOMAIN kept |->
                IF Hit(kept[i]) THEN Put(kept[i], "silent", TRUE) ELSE kept[i]]

RenderResolveOne(st, u) ==
    IF u.name \in DOMAIN st /\ u.arg \in DOMAIN st[u.name] THEN st
    ELSE Put(st, u.name, Put(IF u.name \in DOMAIN st THEN st[u.name] ELSE EmptyFn,
                             u.arg, [done |-> TRUE]))

RenderListenerStep(ls, u, type, ctx) ==
    IF u.fn = "$listen" THEN
        Append(ls, (IF "node" \in DOMAIN u THEN ("node" :> u.node) ELSE EmptyFn)
                   @@ (IF "arg" \in DOMAIN u THEN ("arg" :> u.arg) ELSE EmptyFn)
                   @@ [name |-> u.name, type |-> type, ctx |-> ctx])
    ELSE LET SameNode(l) == IF "node" \in DOMAIN u
                            THEN "node" \in DOMAIN l /\ l.node = u.node
                            ELSE "node" \notin DOMAIN l
             SameArg(l) == IF "arg" \in DOMAIN u
                           THEN "arg" \in DOMAIN l /\ l.arg = u.arg
                           ELSE "arg" \notin DOMAIN l
             mine == {n \in DOMAIN ls :
                         /\ ls[n].name = u.name
                         /\ ls[n].ctx.self = u.to
                         /\ SameNode(ls[n])
                         /\ SameArg(ls[n])}
             same == {n \in mine : ls[n].ctx = ctx}
             among == IF same # {} THEN same ELSE mine
             first == CHOOSE n \in among : \A m \in among : n <= m
         IN IF mine = {} THEN ls
            ELSE SubSeq(ls, 1, first - 1) \o SubSeq(ls, first + 1, Len(ls))

ApplyRenderEffect(env, rendered, type, ctx, hydrating) ==
    IF "renderEffect" \notin DOMAIN rendered THEN env
    ELSE LET r == rendered.renderEffect
             norm(u) == IF "to" \in DOMAIN u /\ u.to = Self THEN [u EXCEPT !.to = ctx.self] ELSE u
         IN IF ~Assert(~Flushes(r),
                       "FlushSync cannot be used in WithSideEffect during render")
               \/ ~Assert(\A i \in DOMAIN r.updates :
                             r.updates[i].fn \in {"$ref", "$resolve", "$world", "$listen", "$unlisten"},
                          "WithSideEffect only accepts world writes, SetRef, tasks, Cancel, Resolve, SetWorld, Listen, or Unlisten; use Rerender for state updates during render")
            THEN env
            ELSE LET ups == [i \in DOMAIN r.updates |-> norm(r.updates[i])]
                     nextRefs == FoldSeq(WriteRef, env.refs,
                                         SelectSeq(ups, LAMBDA u : u.fn = "$ref"))
                     nextWorld == FoldSeq(LAMBDA w, u : u.patch @@ w, r.world,
                                          SelectSeq(ups, LAMBDA u : u.fn = "$world"))
                     nextSettled == FoldSeq(RenderResolveOne, env.settled,
                                            SelectSeq(ups, LAMBDA u : u.fn = "$resolve"))
                     nextTasks == RenderCancelTasks(env.tasks, ctx.self, r)
                                  \o [n \in 1..Len(r.tasks) |-> [type |-> type, ctx |-> ctx] @@ r.tasks[n]]
                     nextLs == FoldSeq(LAMBDA ls, u : RenderListenerStep(ls, u, type, ctx),
                                       env.eventListeners,
                                       SelectSeq(ups, LAMBDA u : u.fn \in {"$listen", "$unlisten"}))
                 IN [world |-> nextWorld,
                     snapshot |-> IF hydrating THEN env.snapshot ELSE nextWorld,
                     refs |-> nextRefs,
                     tasks |-> nextTasks,
                     settled |-> nextSettled,
                     eventListeners |-> nextLs]

ReadRefs(reads, refs, self) ==
    [n \in DOMAIN reads |->
        IF self \in DOMAIN refs /\ n \in DOMAIN refs[self]
        THEN refs[self][n]
        ELSE reads[n]]

ResetMountRefs(env, baseRefs, self) ==
    [env EXCEPT !.refs =
        IF self \in DOMAIN baseRefs THEN Put(@, self, baseRefs[self])
        ELSE RestrictRecord(@, DOMAIN @ \ {self})]

RenderOnce(cfg, prev, qState, env) ==
    LET read == ReadRefs(cfg.reads, env.refs, cfg.self)
        at == [cfg.at EXCEPT !.world = env.snapshot, !.liveWorld = env.world, !.refs = env.refs]
        derived == Derive(cfg.hooks, cfg.el.props, prev, at,
                          [state |-> read @@ qState, deps |-> EmptyFn, run |-> <<>>,
                           behind |-> FALSE])
        state == IF "getDerivedStateFromProps" \in cfg.methods
                 THEN Apply("getDerivedStateFromProps", cfg.next, cfg.about)
                 ELSE IF cfg.catching THEN cfg.next
                 ELSE derived.state
        renderState == IF cfg.hasCtx THEN ("context" :> cfg.ctxVal) @@ state ELSE state
        rendered == Render(cfg.el.type, cfg.el.props, renderState, env.world)
        ctx == IF cfg.hasCtx
               THEN [self |-> cfg.self, parent |-> cfg.parent, root |-> cfg.root,
                     props |-> cfg.el.props, state |-> state, context |-> cfg.ctxVal]
               ELSE [self |-> cfg.self, parent |-> cfg.parent, root |-> cfg.root,
                     props |-> cfg.el.props, state |-> state]
        env1 == ApplyRenderEffect(env, rendered, cfg.el.type, ctx, cfg.hydrating)
    IN [derived |-> derived, state |-> state, rendered |-> rendered,
        env |-> env1, hadEffect |-> "renderEffect" \in DOMAIN rendered]

RECURSIVE RenderLoop(_, _, _, _, _, _, _, _)
RenderLoop(cfg, prev, qState, env, passLog, n, hadEffect, replaying) ==
    LET step == RenderOnce(cfg, prev, qState, env)
        derived == step.derived
        state == step.state
        rendered == step.rendered
        env1 == step.env
        anyEffect == hadEffect \/ step.hadEffect
        rerendering == "rerender" \in DOMAIN rendered
        doubleMemos == n = 0 /\ ReactMajor >= 19 /\ cfg.strict
    IN IF rendered.error THEN
           [error |-> TRUE, suspend |-> FALSE, rendered |-> rendered,
            qState |-> qState, state |-> state, derived |-> derived,
            env |-> env1, log |-> <<>>]
       ELSE IF rendered.suspend THEN
           [error |-> FALSE, suspend |-> TRUE, rendered |-> rendered,
            qState |-> qState, state |-> state, derived |-> derived,
            env |-> env1,
            log |-> IF ~Trace THEN <<>>
                    ELSE passLog \o PassLog(cfg.el, derived.run, FALSE)]
       ELSE IF rerendering THEN
           IF ~ValidRerender(rendered.rerender, cfg.class, cfg.self, cfg.stateKeys) THEN
               [error |-> TRUE, suspend |-> FALSE, rendered |-> rendered,
                qState |-> qState, state |-> state, derived |-> derived,
                env |-> env1, log |-> <<>>]
           ELSE IF n >= MaxReRenders THEN
               [error |-> TRUE, suspend |-> FALSE, rendered |-> rendered,
                qState |-> qState, state |-> state, derived |-> derived,
                env |-> env1, log |-> <<>>]
           ELSE LET nextQ == FoldSeq(LAMBDA s, u : Queue!ApplyUpdateWith(s, u, env1.world),
                                     qState, rendered.rerender)
                    nextPrev == [prev EXCEPT !.state = derived.state,
                                             !.deps = derived.deps]
                    nextLog == IF ~Trace THEN <<>>
                               ELSE passLog \o PassLog(cfg.el, derived.run, doubleMemos)
                IN RenderLoop(cfg, nextPrev, nextQ, env1, nextLog, n + 1, anyEffect, replaying)
       ELSE LET finalPass == IF ~Trace THEN <<>>
                             ELSE passLog \o PassLog(cfg.el, derived.run, doubleMemos)
                fullLog == IF ~Trace THEN <<>>
                           ELSE IF ~cfg.strict THEN finalPass
                           ELSE IF ReactMajor = 18 THEN finalPass \o finalPass
                           ELSE Append(finalPass, Rendered(cfg.el))
                replay ==
                    IF ~cfg.strict \/ replaying \/ ~anyEffect THEN
                        [rendered |-> rendered, qState |-> qState, state |-> state,
                         derived |-> derived, env |-> env1]
                    ELSE IF ReactMajor = 18
                    THEN LET keptTasks == IF cfg.mount
                                          THEN SelectSeq(env1.tasks, LAMBDA t : t.ctx.self = cfg.self)
                                          ELSE <<>>
                             replayEnv == IF cfg.mount
                                          THEN [ResetMountRefs(env1, cfg.baseRefs, cfg.self)
                                                EXCEPT !.tasks = SelectSeq(@, LAMBDA t : t.ctx.self # cfg.self)]
                                          ELSE env1
                             second == RenderLoop(cfg, cfg.initPrev, cfg.initQ, replayEnv,
                                                  <<>>, 0, FALSE, TRUE)
                         IN IF keptTasks = <<>> THEN second
                            ELSE [second EXCEPT !.env.tasks = keptTasks \o @]
                    ELSE RenderOnce(cfg, prev, qState, env1) @@ [qState |-> qState]
            IN [error |-> FALSE, suspend |-> FALSE, rendered |-> replay.rendered,
                qState |-> replay.qState, state |-> replay.state,
                derived |-> replay.derived, env |-> replay.env, log |-> fullLog]

BailRender(cfg, prev, qState, env) ==
    LET first == RenderOnce(cfg, prev, qState, env)
    IN IF cfg.strict /\ first.hadEffect
       THEN RenderOnce(cfg, prev, qState, first.env).env
       ELSE first.env

(* A component. forced: its parent rendered, so it was given a new element.*)
Component(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        blank == NewNode(element, gen)
        init == InitState(element.type, element.props)
        declared == "$hooks" \in DOMAIN init
        hooks == IF declared THEN init["$hooks"] ELSE <<>>
        class == "$class" \in DOMAIN init
        methods == IF class THEN init["$class"] ELSE {}
        hasCtx == "$context" \in DOMAIN init
        reads == IF "$reads" \in DOMAIN init THEN init["$reads"] ELSE EmptyFn
        queued == IF declared \/ class \/ "$reads" \in DOMAIN init \/ hasCtx
                  THEN RestrictRecord(init, DOMAIN init \ {"$hooks", "$class", "$reads", "$context"})
                  ELSE init
        old == IF mount THEN [blank EXCEPT !.state = queued, !.base = queued]
               ELSE tree[path]
        P == IF class THEN Queue!ProcessWith(old.base, old.q, lanes, acc.world)
             ELSE Queue!ProcessHooks(old.base, old.q, lanes, acc.world)
        reshown == ~mount /\ old.hidden
        changed == ~mount /\ P.processed /\ \E h \in DOMAIN P.state : P.state[h] # old.state[h]
        ctxVal == IF hasCtx THEN Read(acc.env, init["$context"]) ELSE 0
        \* A new value from a provider renders its consumers, memo or not.
        provided == ~mount /\ ((\E i \in DOMAIN hooks :
                                   /\ hooks[i].kind = "context"
                                   /\ Moved(acc.env, hooks[i], old))
                               \/ (hasCtx /\ ctxVal # old.deps["$context"]))
        \* A hidden component is not subscribed to its stores.
        torn == ~mount /\ ~old.off /\ \E i \in DOMAIN hooks :
                    /\ hooks[i].kind = "store"
                    /\ Apply(hooks[i].name, acc.world,
                             SnapshotArg(hooks[i], [path |-> path, gen |-> gen],
                                         element.props, acc.refs, FALSE))
                       # old.state[hooks[i].name]
        \* Optimistic updates hold until the transition around them renders.
        opt == (IF "transition" \in lanes /\ "held" \notin lanes THEN <<>> ELSE old.opt)
               \o SelectSeq(old.q, LAMBDA u : u.fn = "$optimistic" /\ u.lane \in lanes)
        \* A transition render brings a lagging deferred value up to date.
        caught == ~mount /\ "transition" \in lanes /\ \E i \in DOMAIN hooks :
                      /\ hooks[i].kind = "deferred"
                      /\ old.state[hooks[i].name] # Field(old.state, element.props, hooks[i].of)
        \* A class renders for any setState, even one that changes nothing.
        catching == path \in acc.failed
        need == \/ catching \/ mount \/ changed \/ provided \/ torn \/ caught \/ (~mount /\ opt # old.opt)
                \/ class /\ P.processed
                \/ element.props # old.el.props
                \/ forced /\ ~element.memo
        \* The refs this render reads: its effects and handlers keep them.
        mine == [path |-> path, gen |-> gen]
        read == [n \in DOMAIN reads |->
                    IF mine \in DOMAIN acc.refs /\ n \in DOMAIN acc.refs[mine]
                    THEN acc.refs[mine][n]
                    ELSE reads[n]]
        at == [env |-> acc.env, world |-> acc.snapshot, liveWorld |-> acc.world,
               refs |-> acc.refs, lanes |-> lanes, opt |-> opt,
               self |-> mine]
        derived0 == Derive(hooks, element.props, old, at,
                           [state |-> read @@ P.state, deps |-> EmptyFn, run |-> <<>>,
                            behind |-> FALSE])
        about == [type |-> element.type, props |-> element.props]
        \* An error is one more update; getDerivedStateFromProps follows it.
        next == IF catching THEN Apply("getDerivedStateFromError", P.state, about)
                ELSE P.state
        initState == IF ~need THEN (IF P.processed THEN P.state @@ old.state ELSE old.state)
                     ELSE IF "getDerivedStateFromProps" \in methods
                     THEN Apply("getDerivedStateFromProps", next, about)
                     ELSE IF catching THEN next
                     ELSE derived0.state
        \* shouldComponentUpdate: the instance takes the new props and state
        \* all the same, and does not render.
        skip == /\ ~mount /\ need /\ ~catching /\ ~provided /\ "shouldComponentUpdate" \in methods
                /\ ~Apply("shouldComponentUpdate",
                          [type |-> element.type, props |-> old.el.props, state |-> old.state],
                          [props |-> element.props, state |-> initState])
        lifecycle == <<ClassEffect(IF mount THEN <<>> ELSE <<old.el.props, old.state>>)>>
        self == mine
        rootSelf == IF acc.root = NoInstance THEN self ELSE acc.root
        \* The props that are the objects it had: all of them if its element is
        \* the same, else those its owner passed on from props that were.
        same == IF forced THEN Elements(element.props) \cap acc.same ELSE Elements(element.props)
        makeCtx(st) == IF hasCtx
                       THEN [self |-> self, parent |-> acc.parent, root |-> rootSelf,
                             props |-> element.props, state |-> st, context |-> ctxVal]
                       ELSE [self |-> self, parent |-> acc.parent, root |-> rootSelf,
                             props |-> element.props, state |-> st]
        bailCtx == makeCtx(initState)
        \* setState callbacks run once, in FIFO order, right after componentDidUpdate
        \* (and still run when shouldComponentUpdate returns FALSE).
        callbacks == [i \in 1..Len(P.callbacks) |->
                         [kind |-> "layout", tag |-> "callback", id |-> P.callbacks[i],
                          deps |-> <<>>, go |-> TRUE, ctx |-> bailCtx, old |-> bailCtx,
                          oldDeps |-> <<>>]]
        cfg == [el |-> element, hooks |-> hooks, read |-> read, reads |-> reads, at |-> at,
                world |-> acc.world, class |-> class, self |-> self,
                parent |-> acc.parent, root |-> rootSelf,
                hydrating |-> acc.hydrating, mount |-> mount, baseRefs |-> acc.refs,
                initPrev |-> old, initQ |-> P.state,
                stateKeys |-> DOMAIN queued, strict |-> StrictMode /\ ~acc.server,
                hasCtx |-> hasCtx, ctxVal |-> ctxVal, methods |-> methods,
                catching |-> catching, about |-> about, next |-> next]
        \* By hook and lane: TLC cannot compare the args of the two updates.
        due == \E n \in DOMAIN P.queue :
                           P.queue[n].hook = "$deferred" /\ P.queue[n].lane = "transition"
        \* Calling the component reads its queues: a dropped update of a lane
        \* that is not rendered stays, and now asks for a render of its own.
        called == IF need THEN ~skip ELSE P.processed
        missed == IF called THEN old.stale \ lanes ELSE {}
        bailBase == IF ~need /\ ~P.processed THEN old.base
                    ELSE IF class /\ need /\ P.queue = <<>> THEN initState ELSE P.base
        bailQ == FoldSeq(Append, P.queue,
                         SelectSeq(<<Missed(self, "sync"), Missed(self, "default"),
                                     Missed(self, "transition")>>,
                                   LAMBDA u : u.lane \in missed))
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
    IN IF /\ "$reads" \in DOMAIN init
          /\ Assert(/\ ~class
                    /\ DOMAIN reads \cap (DOMAIN queued \cup {hooks[i].name : i \in DOMAIN hooks}) = {},
                    "WithReads is for a function component, and a ref it names is no state of it")
          /\ FALSE
       THEN acc
       ELSE IF /\ hasCtx
               /\ ~Assert(class /\ "context" \notin DOMAIN queued,
                          "WithContext is for a class component, and context is not a field of its state")
       THEN acc
       ELSE IF /\ acc.off /\ need /\ \E i \in DOMAIN hooks : hooks[i].kind = "deferred"
          /\ Assert(FALSE, "useDeferredValue is not modelled in a hidden Activity")
       THEN acc
       ELSE IF need /\ ~skip THEN
           LET res == RenderLoop(cfg, old, P.state, EnvOf(acc), <<>>, 0, FALSE, FALSE)
               finalRendered == res.rendered
               finalState == res.state
               finalDerived == res.derived
               ctx == makeCtx(finalState)
               \* componentDidCatch runs once, in the commit that shows the fallback.
               catch == IF catching /\ "componentDidCatch" \in methods
                        THEN <<[kind |-> "layout", tag |-> "catch", id |-> "class",
                                deps |-> <<>>, go |-> TRUE, ctx |-> ctx, old |-> ctx,
                                oldDeps |-> <<>>]>>
                        ELSE <<>>
               \* React's own effect for each external store comes before the others,
               \* unless the render lists its StoreSubscription among them.
               stores == SelectSeq(hooks, LAMBDA h : h.kind = "store")
               placed == {finalRendered.effects[i].id : i \in
                             {j \in DOMAIN finalRendered.effects : finalRendered.effects[j].tag = "subscribe"}}
               depsOf(h) == [j \in DOMAIN h.deps |-> Field(finalState, element.props, h.deps[j])]
               own == SelectSeq(stores, LAMBDA h : h.name \notin placed)
               subscriptions == [i \in DOMAIN own |->
                   [PassiveEffect(own[i].name, depsOf(own[i])) EXCEPT !.tag = "store"]]
               effects ==
                   IF Assert(placed \subseteq {stores[i].name : i \in DOMAIN stores},
                             "StoreSubscription names a store that UseSyncExternalStore does not declare")
                   THEN [i \in DOMAIN finalRendered.effects |->
                            LET e == finalRendered.effects[i]
                            IN IF e.tag # "subscribe" THEN e
                               ELSE [e EXCEPT !.deps = depsOf(stores[CHOOSE n \in DOMAIN stores :
                                                                         stores[n].name = e.id])]]
                   ELSE finalRendered.effects
               owner == [owner |-> element.type, key |-> element.key, ctx |-> ctx]
               out == [finalRendered EXCEPT !.children =
                           [i \in DOMAIN @ |-> Made(path, Owned(@[i], owner))]]
               kept == IF finalDerived.behind /\ ~due
                       THEN Append(P.queue, CatchUp(self)) ELSE P.queue
               q == FoldSeq(Append, kept,
                            SelectSeq(<<Missed(self, "sync"), Missed(self, "default"),
                                        Missed(self, "transition")>>,
                                      LAMBDA u : u.lane \in missed))
               \* getDerivedStateFromProps also writes the base of the update queue.
               base == IF class THEN (IF P.queue = <<>> THEN finalState ELSE P.base)
                       ELSE [h \in DOMAIN P.base |->
                                IF h \in P.skipped THEN P.base[h] ELSE res.qState[h]]
               node == [old EXCEPT !.el = element, !.state = finalState, !.base = base, !.opt = opt,
                                   !.deps = IF hasCtx THEN ("$context" :> ctxVal)
                                            ELSE finalDerived.deps,
                                   !.q = q, !.hidden = FALSE, !.fresh = FALSE,
                                   !.reattach = reshown,
                                   !.parent = acc.parent, !.root = rootSelf,
                                   !.stale = IF called THEN {} ELSE @,
                                   !.last = IF acc.under THEN ctx ELSE @]
               logged == [WithEnv(started, res.env) EXCEPT !.log = IF Trace THEN @ \o res.log ELSE @]
           IN IF /\ acc.off /\ (res.error \/ res.suspend)
                 /\ Assert(FALSE, "A component that throws or suspends is not modelled in a hidden Activity")
              THEN acc
              ELSE IF res.error THEN [WithEnv(started, res.env) EXCEPT !.err = TRUE, !.errored = TRUE]
              ELSE IF res.suspend THEN
                  [WithEnv(started, res.env) EXCEPT !.susp = TRUE,
                       !.waits = IF "wait" \in DOMAIN finalRendered
                                 THEN AddWait(@, finalRendered.wait.name, finalRendered.wait.arg)
                                 ELSE @,
                       !.log = IF ~Trace THEN @ ELSE @ \o res.log]
              ELSE LET below == Children([Done(logged, path)
                                            EXCEPT !.parent = self, !.root = rootSelf, !.same = same],
                                         path, out.children,
                                         TRUE, lanes, 1, stop)
                       done == [node EXCEPT
                                   !.fx = Effects(old, IF class THEN lifecycle
                                                      ELSE subscriptions \o effects, ctx)
                                          \o catch \o callbacks,
                                   !.events = out.events,
                                   !.eventFn = IF "eventFn" \in DOMAIN out THEN <<out.eventFn>> ELSE <<>>,
                                   !.alt = changed \/ (@ /\ ~forced),
                                   !.kids = ChildPaths(below, path, out.children, 1)]
                   IN [below EXCEPT !.nodes = Put(@, path, done),
                                    !.parent = acc.parent, !.root = acc.root, !.same = acc.same]
       ELSE LET \* An update that left the state as it was: render, then stop.
                bailEnv == IF P.processed /\ ~skip
                           THEN BailRender(cfg, old, P.state, EnvOf(acc))
                           ELSE EnvOf(acc)
                seen == IF P.processed /\ ~skip
                        THEN Done(RenderLog(WithEnv(started, bailEnv), element, <<>>), path)
                        ELSE started
                below == FoldSeq(LAMBDA a, c : Bail(a, c, lanes, stop),
                                 [seen EXCEPT !.parent = self, !.root = rootSelf, !.same = same], old.kids)
                node == [old EXCEPT !.el = element, !.state = initState, !.base = bailBase, !.opt = opt,
                                    !.deps = IF hasCtx THEN ("$context" :> ctxVal) ELSE @,
                                    !.q = bailQ, !.hidden = FALSE, !.fresh = FALSE,
                                    !.reattach = reshown,
                                    !.parent = acc.parent, !.root = rootSelf,
                                    !.stale = IF called THEN {} ELSE @,
                                    !.last = IF skip /\ acc.under THEN bailCtx ELSE @]
                done == [node EXCEPT
                            \* this is the latest, also after a skip.
                            !.fx = (IF skip
                                    THEN [n \in DOMAIN @ |->
                                             [@[n] EXCEPT !.go = FALSE, !.ctx = bailCtx]]
                                    ELSE Quiet(@)) \o callbacks,
                            !.alt = @ /\ ~P.processed /\ ~forced,
                            !.kids = SelectSeq(old.kids, LAMBDA c : c \in DOMAIN below.nodes)]
            IN [below EXCEPT !.nodes = Put(@, path, done),
                             !.parent = acc.parent, !.root = acc.root, !.same = acc.same]

SubtreeOf(nodes, root) ==
    [p \in {q \in DOMAIN nodes : q = root \/ Below(root, q)} |-> nodes[p]]

RECURSIVE Html(_, _)
Html(nodes, path) ==
    LET node == nodes[path]
        below == FoldSeq(LAMBDA a, c : a \o Html(nodes, c), <<>>, node.kids)
    IN CASE node.type = "$suspense" -> <<[suspense |-> TRUE]>>
         [] node.type = "$text" -> <<[text |-> node.el.props.value]>>
         [] node.type \in {"$host", "$form"} -> <<[open |-> TRUE]>> \o below \o <<[close |-> TRUE]>>
         [] OTHER -> below

\* The HTML inside a $suspense boundary at `path`, stopping at any nested $suspense.
BoundaryHtml(nodes, path) ==
    FoldSeq(LAMBDA a, c : a \o Html(nodes, c), <<>>, nodes[path].kids)

BumpedLane(lanes) ==
    IF ReactMajor >= 19 THEN
        IF "sync" \in lanes \/ "default" \in lanes THEN "sync"
        ELSE IF "transition" \in lanes THEN "transition"
        ELSE ""
    ELSE
        IF "default" \in lanes THEN "default"
        ELSE IF "transition" \in lanes THEN "transition"
        ELSE ""

(* A Suspense boundary. Its kids are the content, then the fallback.       *)
Boundary(acc, path, element, forced, lanes, stop) ==
    IF acc.off /\ Assert(FALSE, "Suspense is not modelled in a hidden Activity")
    THEN acc ELSE
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        probe == [started EXCEPT !.susp = FALSE, !.waits = EmptyFn,
                                  !.log = <<>>, !.pre = <<>>, !.prerenders = <<>>]
        shown == [old EXCEPT !.el = element, !.fresh = FALSE, !.hidden = FALSE,
                             !.deps = acc.env]
    IN IF acc.server THEN
           LET first == Children(probe, path, element.children, TRUE, lanes, 1, FALSE)
           IN IF ~first.susp THEN
                  LET kids == ChildPaths(first, path, element.children, 1)
                      node == [shown EXCEPT !.showing = "content", !.kids = kids,
                                            !.content = kids, !.fallback = <<>>,
                                            !.waits = EmptyFn]
                  IN [first EXCEPT !.nodes = Put(@, path, node), !.susp = acc.susp,
                                   !.waits = acc.waits,
                                   !.log = acc.log \o @, !.pre = acc.pre \o @]
              ELSE
                  LET spare == Children([WithEnv(probe, EnvOf(first)) EXCEPT !.nodes = acc.nodes, !.log = <<>>, !.pre = <<>>],
                                        path, element.fallback, TRUE, lanes, -1, FALSE)
                      others == ChildPaths(spare, path, element.fallback, -1)
                      node == [shown EXCEPT !.showing = "fallback", !.kids = others,
                                            !.content = <<>>, !.fallback = others,
                                            !.waits = first.waits]
                  IN [WithEnv(acc, EnvOf(spare)) EXCEPT !.nodes = Put(spare.nodes, path, node),
                                 !.gens = spare.gens,
                                 !.err = @ \/ first.err \/ spare.err,
                                 !.errored = @ \/ first.errored \/ spare.errored,
                                 !.log = @ \o first.log,
                                 !.pre = @ \o first.pre \o spare.log \o spare.pre]
       ELSE IF acc.hydrating /\ mount THEN
           LET hasServer == path \in DOMAIN acc.serverNodes /\ acc.serverNodes[path].type = "$suspense"
               ssr == IF ~hasServer THEN "aborted"
                      ELSE IF acc.serverNodes[path].showing = "content" THEN "ready"
                      ELSE IF acc.streaming THEN "streaming"
                      ELSE "aborted"
               stree == IF hasServer /\ ssr \in {"ready", "streaming"}
                        THEN SubtreeOf(acc.serverNodes, path)
                        ELSE EmptyFn
               node == [shown EXCEPT !.showing = "dehydrated", !.kids = <<>>,
                                     !.content = <<>>, !.fallback = <<>>,
                                     !.waits = EmptyFn, !.ssr = ssr,
                                     !.ssrTree = stree, !.ssrTried = FALSE]
           IN [started EXCEPT !.nodes = Put(@, path, node)]
       ELSE IF ~mount /\ old.showing = "dehydrated" THEN
           LET bumped == BumpedLane(lanes)
           IN IF path \notin acc.hydrate /\ ~fresh THEN
                  [started EXCEPT !.nodes = Put(@, path, old)]
              ELSE IF path \notin acc.hydrate /\ old.ssr \in {"ready", "streaming"}
                      /\ bumped # "" /\ old.ssrLane # bumped THEN
                  IF ReactMajor >= 19 THEN
                      [started EXCEPT !.nodes = Put(@, path, old),
                                      !.hydrateFirst = @ \cup {path}]
                  ELSE LET peek == Children(probe, path, element.children, TRUE, lanes, 1, FALSE)
                           peekFb == IF peek.susp
                                     THEN Children([probe EXCEPT !.nodes = acc.nodes, !.log = <<>>],
                                                   path, element.fallback, TRUE, lanes, -1, FALSE).log
                                     ELSE <<>>
                       IN [started EXCEPT !.nodes = Put(@, path, old),
                                          !.hydrateFirst = @ \cup {path},
                                          !.log = @ \o peek.log \o peekFb]
              ELSE IF path \in acc.hydrate /\ old.ssr = "streaming" THEN
                  LET node == [old EXCEPT !.el = element, !.fresh = FALSE,
                                          !.hidden = FALSE, !.deps = acc.env,
                                          !.ssrLane = IF acc.ssrLane # "" THEN acc.ssrLane ELSE @]
                  IN [started EXCEPT !.nodes = Put(@, path, node)]
              ELSE
                  LET tryReady == path \in acc.hydrate /\ old.ssr = "ready"
                      hprobe == [started EXCEPT !.susp = FALSE, !.waits = EmptyFn,
                                                !.log = <<>>, !.pre = <<>>, !.prerenders = <<>>,
                                                !.hydrating = TRUE, !.serverNodes = old.ssrTree]
                      hfirst == Children(hprobe, path, element.children, TRUE, lanes, 1,
                                         IF ReactMajor = 18 THEN FALSE ELSE TRUE)
                      hkids == ChildPaths(hfirst, path, element.children, 1)
                      hnode == [shown EXCEPT !.showing = "content", !.kids = hkids,
                                             !.content = hkids, !.fallback = <<>>,
                                             !.waits = EmptyFn, !.ssr = "",
                                             !.ssrTree = EmptyFn, !.ssrTried = FALSE,
                                             !.ssrLane = ""]
                      matched == BoundaryHtml(old.ssrTree, path)
                                 = BoundaryHtml(Put(hfirst.nodes, path, hnode), path)
                      keptReady ==
                          IF hfirst.susp THEN
                              LET node == [old EXCEPT !.el = element, !.fresh = FALSE,
                                                      !.hidden = FALSE, !.deps = acc.env,
                                                      !.ssrTried = TRUE, !.waits = hfirst.waits,
                                                      !.ssrLane = IF acc.ssrLane # "" THEN acc.ssrLane ELSE @]
                                  henv == [EnvOf(hfirst) EXCEPT !.refs = DropUncommittedRefs(hfirst.refs, acc.refs, path)]
                              IN [WithEnv(acc, henv) EXCEPT !.nodes = Put(@, path, node),
                                             !.err = @ \/ hfirst.err,
                                             !.errored = @ \/ hfirst.errored,
                                             !.log = @ \o hfirst.log]
                          ELSE [hfirst EXCEPT !.nodes = Put(@, path, hnode),
                                              !.susp = acc.susp, !.waits = acc.waits,
                                              !.hydrating = acc.hydrating,
                                              !.serverNodes = acc.serverNodes,
                                              !.log = acc.log \o @, !.pre = acc.pre \o @,
                                              !.prerenders = acc.prerenders \o @]
                  IN IF tryReady /\ (hfirst.susp \/ matched) THEN keptReady
                     ELSE
                         LET recov == (old.ssr = "aborted")
                                      \/ (path \in acc.hydrate /\ old.ssr = "ready")
                                      \/ ReactMajor = 18
                             nextRecov == IF recov THEN {path} ELSE {}
                             delayed == path \notin acc.hydrate /\ old.ssr = "ready"
                                        /\ "transition" \in lanes
                             delayWaits == IF delayed THEN MergeWaits(acc.waits, old.waits)
                                           ELSE acc.waits
                             cprobe == [started EXCEPT !.susp = FALSE, !.waits = EmptyFn,
                                                       !.log = <<>>, !.pre = <<>>, !.prerenders = <<>>,
                                                       !.hydrating = FALSE, !.serverNodes = EmptyFn,
                                                       !.snapshot = acc.world]
                             cfirst == Children(cprobe, path, element.children, TRUE, lanes, 1,
                                                ReactMajor >= 19)
                         IN IF ~cfirst.susp THEN
                                LET ckids == ChildPaths(cfirst, path, element.children, 1)
                                    cnode == [shown EXCEPT !.showing = "content", !.kids = ckids,
                                                           !.content = ckids, !.fallback = <<>>,
                                                           !.waits = EmptyFn, !.ssr = "",
                                                           !.ssrTree = EmptyFn, !.ssrTried = FALSE,
                                                           !.ssrLane = ""]
                                IN [cfirst EXCEPT !.nodes = Put(@, path, cnode),
                                                   !.susp = acc.susp, !.waits = delayWaits,
                                                   !.delay = @ \/ delayed,
                                                   !.hydrating = acc.hydrating,
                                                   !.serverNodes = acc.serverNodes,
                                                   !.snapshot = acc.snapshot,
                                                   !.recovered = acc.recovered \cup @ \cup nextRecov,
                                                   !.noReplay = acc.noReplay \cup @ \cup {path},
                                                   !.log = acc.log \o @, !.pre = acc.pre \o @,
                                                   !.prerenders = acc.prerenders \o @]
                            ELSE
                                LET cenv == [EnvOf(cfirst) EXCEPT !.refs = DropUncommittedRefs(cfirst.refs, acc.refs, path)]
                                    cspare == Children([WithEnv(cprobe, cenv) EXCEPT !.nodes = acc.nodes,
                                                                      !.log = <<>>, !.pre = <<>>,
                                                                      !.prerenders = <<>>],
                                                       path, element.fallback, TRUE, lanes, -1, FALSE)
                                    cothers == ChildPaths(cspare, path, element.fallback, -1)
                                    cnode == [shown EXCEPT !.showing = "fallback", !.kids = cothers,
                                                           !.content = <<>>, !.fallback = cothers,
                                                           !.waits = cfirst.waits, !.ssr = "",
                                                           !.ssrTree = EmptyFn, !.ssrTried = FALSE,
                                                           !.ssrLane = ""]
                                    cjob == IF ReactMajor = 18 THEN <<>>
                                            ELSE <<[path |-> path, children |-> element.children,
                                                    forced |-> TRUE, lanes |-> lanes,
                                                    env |-> acc.env, parent |-> acc.parent,
                                                    root |-> acc.root, same |-> acc.same,
                                                    under |-> acc.under, off |-> acc.off]>>
                                IN [WithEnv(acc, EnvOf(cspare)) EXCEPT !.nodes = Put(cspare.nodes, path, cnode),
                                               !.gens = cspare.gens,
                                               !.err = @ \/ cfirst.err \/ cspare.err,
                                               !.errored = @ \/ cfirst.errored \/ cspare.errored,
                                               !.waits = IF delayed THEN MergeWaits(delayWaits, cfirst.waits) ELSE @,
                                               !.delay = @ \/ delayed \/ cfirst.delay \/ cspare.delay,
                                               !.recovered = @ \cup cfirst.recovered \cup cspare.recovered \cup nextRecov,
                                               !.noReplay = @ \cup cfirst.noReplay \cup cspare.noReplay \cup {path},
                                               !.hydrateFirst = @ \cup cfirst.hydrateFirst \cup cspare.hydrateFirst,
                                               !.log = @ \o cfirst.log \o cspare.log,
                                               !.prerenders = @ \o cspare.prerenders \o cjob]
       ELSE
           LET \* React 19 also tries again when a context above has a new value.
               moved == ReactMajor >= 19 /\ ~mount /\ old.showing = "fallback" /\ acc.env # old.deps
               retrying == path \in acc.retry
               \* A fallback's content is left alone until the boundary gets a new
               \* element or there is a retry.
               idle == ~mount /\ old.showing = "fallback" /\ ~fresh /\ ~moved /\ ~retrying
               again == fresh \/ old.showing = "fallback"
               first == IF idle THEN [probe EXCEPT !.susp = TRUE, !.waits = old.waits]
                        ELSE Children(probe, path, element.children, again, lanes, 1,
                                      ReactMajor >= 19)
           IN IF ~first.susp \/ first.abort THEN
                  LET kids == ChildPaths(first, path, element.children, 1)
                      node == [shown EXCEPT !.showing = "content", !.kids = kids,
                                            !.content = kids, !.fallback = <<>>,
                                            !.waits = EmptyFn]
                  IN [first EXCEPT !.nodes = Put(@, path, node), !.susp = acc.susp,
                                   !.waits = IF first.abort THEN first.waits ELSE acc.waits,
                                   !.log = acc.log \o @, !.pre = acc.pre \o @,
                                   !.prerenders = acc.prerenders \o @]
              ELSE IF "transition" \in lanes /\ ~mount /\ old.showing = "content"
                      /\ old.content # <<>> THEN
                  \* A transition never hides what is on screen: it waits.
                  LET fenv == [EnvOf(first) EXCEPT !.refs = DropUncommittedRefs(first.refs, acc.refs, path)]
                      spare == Children([WithEnv(probe, fenv) EXCEPT !.nodes = EmptyFn], path,
                                        element.fallback, TRUE, lanes, -1, FALSE)
                      senv == [EnvOf(spare) EXCEPT !.refs = DropUncommittedRefs(spare.refs, acc.refs, path)]
                  IN [WithEnv(started, senv) EXCEPT !.abort = TRUE, !.waits = first.waits,
                                     !.log = acc.log \o first.log \o spare.log,
                                     !.errored = @ \/ first.errored]
              ELSE
                  LET kept == IF mount THEN <<>> ELSE old.content
                      fenv == [EnvOf(first) EXCEPT !.refs = DropUncommittedRefs(first.refs, acc.refs, path)]
                      hidden == FoldSeq(Hide, [WithEnv(probe, fenv) EXCEPT !.nodes = acc.nodes], kept)
                      spare == Children([hidden EXCEPT !.log = <<>>, !.pre = <<>>, !.prerenders = <<>>],
                                        path, element.fallback,
                                        fresh \/ old.showing = "content", lanes, -1, FALSE)
                      others == ChildPaths(spare, path, element.fallback, -1)
                      waits == IF ~idle /\ ~retrying /\ old.showing = "fallback"
                                  /\ old.waits # EmptyFn /\ first.waits # EmptyFn
                               THEN MergeWaits(old.waits, first.waits)
                               ELSE first.waits
                      node == [shown EXCEPT !.showing = "fallback", !.kids = kept \o others,
                                            !.content = kept, !.fallback = others,
                                            !.waits = waits]
                      job == IF ReactMajor = 18 THEN <<>>
                             ELSE IF mount \/ old.showing = "content" \/ (~idle /\ ~retrying)
                                  THEN <<[path |-> path, children |-> element.children,
                                          forced |-> again, lanes |-> lanes,
                                          env |-> acc.env, parent |-> acc.parent,
                                          root |-> acc.root, same |-> acc.same,
                                          under |-> acc.under, off |-> acc.off]>>
                                  ELSE <<>>
                  IN IF /\ \E n \in DOMAIN kept, p \in DOMAIN tree :
                            /\ tree[p].type = "$activity"
                            /\ p = kept[n] \/ Below(kept[n], p)
                        /\ Assert(FALSE, "An Activity in content that Suspense hides is not modelled")
                     THEN acc ELSE
                     [WithEnv(acc, EnvOf(spare)) EXCEPT !.nodes = Put(spare.nodes, path, node),
                                 !.gens = spare.gens,
                                 !.err = @ \/ first.err \/ spare.err,
                                 !.errored = @ \/ first.errored \/ spare.errored,
                                 !.recovered = @ \cup first.recovered \cup spare.recovered,
                                 !.noReplay = @ \cup first.noReplay \cup spare.noReplay,
                                 !.hydrateFirst = @ \cup first.hydrateFirst \cup spare.hydrateFirst,
                                 !.delay = @ \/ first.delay \/ spare.delay,
                                 !.log = @ \o first.log \o spare.log,
                                 !.prerenders = @ \o spare.prerenders \o job]

(* A DOM element: nothing renders, and its ref is the only effect it has.  *)
(* A new one comes only with a render of the component that owns it.        *)
DomNode(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == mount \/ forced \/ element.props # old.el.props
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        below == Children(started, path, element.children, fresh, lanes, 1, stop)
        node == [old EXCEPT !.el = element, !.hidden = FALSE, !.fresh = FALSE,
                            !.reattach = ~mount /\ old.hidden,
                            !.fx = IF fresh
                                   THEN Effects(old, <<element.props.ref>>, element.props.ctx)
                                   ELSE Quiet(@),
                            !.kids = ChildPaths(below, path, element.children, 1)]
    IN [below EXCEPT !.nodes = Put(@, path, node)]

TextNode(acc, path, element) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
    IN [started EXCEPT !.nodes = Put(@, path,
            [old EXCEPT !.el = element, !.hidden = FALSE, !.fresh = FALSE])]

(* A context provider: its value holds for what is below it. *)
Provide(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == mount \/ forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        inside == [started EXCEPT !.env = Put(@, element.props.context, element.props.value)]
        below == Children(inside, path, element.children, fresh, lanes, 1, stop)
        node == [old EXCEPT !.el = element, !.hidden = FALSE, !.fresh = FALSE,
                            !.kids = ChildPaths(below, path, element.children, 1)]
    IN [below EXCEPT !.nodes = Put(@, path, node), !.env = acc.env]

(* A form holds its own pending status, so a change of it renders only    *)
(* what reads it, not the component the form is in.                       *)
FormNode(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        idle == [pending |-> FALSE, data |-> 0]
        old == IF mount THEN [NewNode(element, gen) EXCEPT !.state = idle, !.base = idle]
               ELSE tree[path]
        P == Queue!ProcessWith(old.base, old.q, lanes, acc.world)
        fresh == mount \/ forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        inside == [started EXCEPT !.env = Put(@, "$formStatus", P.state)]
        below == Children(inside, path, element.children, fresh, lanes, 1, stop)
        node == [old EXCEPT !.el = element, !.state = P.state, !.base = P.base,
                            !.q = P.queue, !.hidden = FALSE, !.fresh = FALSE,
                            !.kids = ChildPaths(below, path, element.children, 1)]
    IN IF Assert(ReactMajor >= 19, "Form needs ReactMajor = 19: React 18 has no form actions")
       THEN [below EXCEPT !.nodes = Put(@, path, node), !.env = acc.env] ELSE acc

(* The committed instances below path, copied as they are.                *)
RECURSIVE Copy(_, _)
Copy(acc, path) ==
    IF /\ tree[path].type = "$suspense"
       /\ Assert(FALSE, "Suspense is not modelled in a hidden Activity")
    THEN acc
    ELSE FoldSeq(Copy, [acc EXCEPT !.nodes = Put(@, path, tree[path])], tree[path].kids)

(* <Activity>. A render without the "offscreen" lane leaves the subtree of *)
(* a hidden one as it was, and remembers that it has to be rendered.       *)
ActivityNode(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == mount \/ forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        hide == element.props.mode = "hidden"
        owed == IF fresh \/ old.owed = "element" THEN "element"
                ELSE IF acc.env # old.deps THEN "context" ELSE old.owed
        node == [old EXCEPT !.el = element, !.hidden = FALSE, !.fresh = FALSE,
                            !.deps = acc.env]
        \* What was held back in a hidden subtree renders with it.
        inner == IF hide THEN {"sync", "default", "offscreen"}
                              \cup (IF "held" \in lanes THEN {} ELSE {"transition"})
                 ELSE IF ~mount /\ old.el.props.mode = "hidden"
                 THEN lanes \cup {"sync", "default"}
                 ELSE lanes
        inside == [started EXCEPT !.under = TRUE, !.off = @ \/ hide]
        below == Children(inside, path, element.children, owed = "element",
                          inner, 1, stop)
        shown == [node EXCEPT !.owed = "",
                              !.kids = ChildPaths(below, path, element.children, 1)]
    IN IF \/ ~Assert(ReactMajor >= 19,
                     "Activity needs ReactMajor = 19: React 18 has no Activity")
          \/ ~Assert(element.props.mode \in {"visible", "hidden"},
                     "The mode of an Activity is \"visible\" or \"hidden\"")
          \/ acc.server /\ Assert(FALSE, "Activity is not modelled in server rendering")
       THEN acc
       ELSE IF hide /\ "offscreen" \notin lanes
       THEN FoldSeq(Copy, [started EXCEPT !.nodes =
                               Put(@, path, [node EXCEPT !.owed = owed])], old.kids)
       ELSE [below EXCEPT !.nodes = Put(@, path, shown), !.under = acc.under,
                          !.off = acc.off]

(* A portal renders what it holds in place; only the DOM differs. *)
PortalNode(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(acc, path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == mount \/ forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        below == Children(started, path, element.children, fresh, lanes, 1, stop)
        node == [old EXCEPT !.el = element, !.hidden = FALSE, !.fresh = FALSE,
                            !.kids = ChildPaths(below, path, element.children, 1)]
    IN IF /\ Assert(~acc.server, "createPortal cannot be rendered on a server")
          /\ Assert(~acc.off, "createPortal is not modelled in a hidden Activity")
       THEN [below EXCEPT !.nodes = Put(@, path, node)] ELSE acc

(* A component, and if something below it threw and it is an error         *)
(* boundary, the component again with its error state.                     *)
Caught(acc, path, element, forced, lanes, stop) ==
    LET first == Component([acc EXCEPT !.err = FALSE], path, element, forced, lanes, stop)
        init == InitState(element.type, element.props)
    IN IF ~first.err THEN [first EXCEPT !.err = acc.err]
       ELSE IF "$class" \notin DOMAIN init THEN first
       ELSE IF /\ "componentDidCatch" \in init["$class"]
               /\ "getDerivedStateFromError" \notin init["$class"]
               /\ Assert(FALSE, "An error boundary needs getDerivedStateFromError: componentDidCatch alone is not modelled")
       THEN first
       ELSE IF "getDerivedStateFromError" \notin init["$class"] THEN first
       ELSE LET second == Component([WithEnv(acc, EnvOf(first)) EXCEPT !.err = FALSE, !.errored = TRUE,
                                                !.log = first.log, !.failed = @ \cup {path}],
                                    path, element, forced, lanes, stop)
            IN [second EXCEPT !.failed = acc.failed, !.err = acc.err \/ second.err]

Walk(acc, path, element, forced, lanes, stop) ==
    CASE element.type = "$provider" -> Provide(acc, path, element, forced, lanes, stop)
      [] element.type = "$suspense" -> Boundary(acc, path, element, forced, lanes, stop)
      [] element.type = "$text" -> TextNode(acc, path, element)
      [] element.type = "$form" -> FormNode(acc, path, element, forced, lanes, stop)
      [] element.type = "$activity" -> ActivityNode(acc, path, element, forced, lanes, stop)
      [] element.type = "$portal" -> PortalNode(acc, path, element, forced, lanes, stop)
      [] element.type = "$host" -> DomNode(acc, path, element, forced, lanes, stop)
      [] OTHER -> Caught(acc, path, element, forced, lanes, stop)

(* Which nodes a hidden Activity is above, once the tree is rendered. One  *)
(* that it shows again sets its effects up with the latest closures.       *)
Concealed(nodes) ==
    IF \A p \in DOMAIN nodes : nodes[p].type # "$activity" THEN nodes ELSE
    LET hiding == {p \in DOMAIN nodes : /\ nodes[p].type = "$activity"
                                        /\ nodes[p].el.props.mode = "hidden"}
        settle(p) ==
            LET node == nodes[p]
                back == p \in DOMAIN tree /\ tree[p].off /\ tree[p].gen = node.gen
            IN IF \E a \in hiding : Below(a, p)
               THEN [node EXCEPT !.off = TRUE, !.hidden = TRUE, !.reattach = FALSE,
                                 !.back = FALSE, !.fresh = FALSE,
                                 !.fx = Disconnected(@)]
               ELSE IF ~back THEN [node EXCEPT !.off = FALSE, !.back = FALSE]
               ELSE [node EXCEPT !.off = FALSE, !.back = TRUE,
                        !.fx = IF node.last = EmptyFn THEN @
                               ELSE [n \in DOMAIN @ |->
                                        \* A subscribe is the function that
                                        \* useCallback kept: that of the last
                                        \* render in which it had to run.
                                        IF \/ @[n].tag \in {"catch", "subscribe"}
                                           \/ @[n].kind \in {"insertion", "event"}
                                        THEN @[n]
                                        ELSE [@[n] EXCEPT !.ctx = node.last]]]
    IN [p \in DOMAIN nodes |-> settle(p)]

RenderTree(root, lanes, world, refs, tasks, settled, eventListeners, cut) ==
    LET walk == Walk(EmptyWalk(world, refs, tasks, settled, eventListeners, cut, {}),
                     Root, root, FALSE, lanes, FALSE)
    IN [walk EXCEPT !.nodes = Concealed(@)]

RetryTree(root, retry, world, refs, tasks, settled, eventListeners) ==
    LET walk == Walk(EmptyWalk(world, refs, tasks, settled, eventListeners, NoCut, retry),
                     Root, root, FALSE, {}, FALSE)
    IN [walk EXCEPT !.nodes = Concealed(@)]

(* Server rendering and hydration *)
ServerRender(root, world) ==
    LET walk == Walk([EmptyWalk(world, EmptyFn, <<>>, EmptyFn, <<>>, NoCut, {}) EXCEPT !.server = TRUE],
                     Root, root, FALSE, {"default"}, FALSE)
    IN [walk EXCEPT !.log = @ \o walk.pre, !.pre = <<>>]

HydrationRender(root, world, refs, tasks, settled, eventListeners, snapshot, serverNodes, streaming) ==
    Walk([EmptyWalk(world, refs, tasks, settled, eventListeners, NoCut, {}) EXCEPT
              !.snapshot = snapshot, !.hydrating = TRUE,
              !.serverNodes = serverNodes, !.streaming = streaming],
         Root, root, FALSE, {"default"}, FALSE)

HydrateTree(root, paths, world, refs, tasks, settled, eventListeners, snapshot, streaming, ssrLane) ==
    LET walk == Walk([EmptyWalk(world, refs, tasks, settled, eventListeners, NoCut, {}) EXCEPT
                          !.snapshot = snapshot, !.streaming = streaming,
                          !.hydrate = paths, !.ssrLane = ssrLane],
                     Root, root, FALSE, {}, FALSE)
    IN [walk EXCEPT !.nodes = Concealed(@)]

StreamRender(path, element, env, world) ==
    LET base == [EmptyWalk(world, EmptyFn, <<>>, EmptyFn, <<>>, NoCut, {}) EXCEPT !.server = TRUE, !.env = env]
        walk == Boundary(base, path, element, TRUE, {"default"}, FALSE)
    IN [walk EXCEPT !.log = @ \o walk.pre, !.pre = <<>>]

PrerenderOne(acc, job) ==
    LET start == [EmptyWalk(acc.world, acc.refs, acc.tasks, acc.settled,
                            acc.eventListeners, NoCut, {})
                  EXCEPT !.env = job.env, !.parent = job.parent, !.root = job.root,
                         !.same = job.same, !.under = job.under, !.off = job.off]
        res == Children(start, job.path, job.children, job.forced, job.lanes, 1, FALSE)
    IN [world |-> res.world,
        refs |-> DropUncommittedRefs(res.refs, acc.refs, job.path),
        tasks |-> res.tasks,
        settled |-> res.settled,
        eventListeners |-> res.eventListeners,
        log |-> acc.log \o res.log]

Prerender(jobs, world, refs, tasks, settled, eventListeners) ==
    FoldSeq(PrerenderOne,
            [world |-> world, refs |-> refs, tasks |-> tasks,
             settled |-> settled, eventListeners |-> eventListeners, log |-> <<>>],
            jobs)
=============================================================================

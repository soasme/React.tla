------------------------------- MODULE React -------------------------------
(***************************************************************************)
(* React: render, commit, effects, batching, keys, StrictMode, transitions *)
(* and Suspense, for a component tree that you describe with constants.    *)
(*                                                                         *)
(* Extend this module, define your components, and check Spec. README.md   *)
(* has a worked example.                                                   *)
(*                                                                         *)
(* A render with its commit and layout effects is one step. Passive        *)
(* effects are a step of their own, since events and finished tasks can    *)
(* come first. A transition's render is also one step, taken at any time   *)
(* after urgent work: React may start it, yield and start again, which     *)
(* runs Render more often and changes nothing else for a pure Render.      *)
(***************************************************************************)
EXTENDS ReactElements

CONSTANTS
    ReactMajor,      \* 18 or 19
    StrictMode,      \* TRUE: a development build under <StrictMode>
    Trace,           \* TRUE: record what runs in `log`; FALSE to check faster
    RootElement,     \* the element given to root.render()
    InitialWorld,    \* everything outside React: servers, stores, the DOM
    Render(_, _, _, _),  \* Render(type, props, state, world): Output or Suspend
    InitState(_, _),     \* InitState(type, props): a record, a field per hook
    Do(_, _, _, _),      \* Do(type, action, ctx, world): Result
    Apply(_, _, _),      \* Apply(fn, value, arg): the functional updaters
    Env(_)               \* Env(world): the Results the outside can produce

ASSUME ReactMajor \in {18, 19}
ASSUME StrictMode \in BOOLEAN /\ Trace \in BOOLEAN

VARIABLES
    tree,      \* the committed instances, a function from path
    gens,      \* per path, how many instances were mounted there
    world,
    tasks,     \* asynchronous work in flight
    refs,      \* per instance, what was written to its refs
    eventListeners, \* who listens for events of the world, in the order they started
    passive,   \* passive effects (and what follows them) not yet run
    flushNow,  \* they run before anything else: the render was synchronous
    blocked,   \* the pending transition waits for something that suspended
    resume,    \* the rest of a handler that waits for its flushSync
    status,    \* "new", "mounted" or "unmounted"
    log,
    clock,     \* units of time passed, under WithClock
    settled    \* per task name and arg, the outcome of a Shared task

vars == <<tree, gens, world, tasks, refs, eventListeners, passive, flushNow, blocked,
          status, log, resume, clock, settled>>

LOCAL Renderer == INSTANCE ReactRender
LOCAL Committer == INSTANCE ReactCommit

LOCAL EmptyTree == [x \in {} |-> 0]
LOCAL Wrappers == {"$quiescent", "$clock", "$tasks", "$hydrate"}
LOCAL Step(el) == IF el.type \in Wrappers THEN Head(el.children) ELSE el
LOCAL Layers == <<RootElement, Step(RootElement), Step(Step(RootElement)),
                  Step(Step(Step(RootElement)))>>
LOCAL LayerOf(t) == SelectSeq(Layers, LAMBDA el : el.type = t)
LOCAL QuietEvents == LayerOf("$quiescent") # <<>>
LOCAL ClockNode == LayerOf("$clock")
LOCAL Clocked == ClockNode # <<>>
LOCAL TasksNode == LayerOf("$tasks")
LOCAL Started == TasksNode # <<>>
LOCAL HydrateNode == LayerOf("$hydrate")
LOCAL Hydrates == HydrateNode # <<>>
LOCAL Streams == Hydrates /\ HydrateNode[1].props.stream
LOCAL ServerWorld == HydrateNode[1].props.world
LOCAL StreamWorld == IF Streams THEN HydrateNode[1].props.ready ELSE InitialWorld
LOCAL Root == Step(Layers[4])

\* The path of the root element.
RootPath == <<[k |-> "", i |-> 1]>>
LOCAL Log(entries) == IF Trace THEN log \o entries ELSE log
LOCAL State(t, w, ts, l) ==
    [tree |-> t, world |-> w, tasks |-> ts, refs |-> refs, eventListeners |-> eventListeners,
     log |-> l, settled |-> settled]

LOCAL NotBlocked == [on |-> FALSE, waits |-> EmptyTree]
LOCAL Put(f, k, v) == (k :> v) @@ f
LOCAL SettledOf(name) == IF name \in DOMAIN settled THEN settled[name] ELSE EmptyTree
LOCAL RecordSettled(task, action) ==
    IF ~IsShared(task) THEN settled
    ELSE LET entry == IF action[1] = "task" /\ Len(action) = 4
                      THEN [outcome |-> action[4]]
                      ELSE [done |-> TRUE]
         IN Put(settled, task.name, Put(SettledOf(task.name), task.arg, entry))
LOCAL DropSettled(s, ts) ==
    IF s = EmptyTree \/ ~\E m \in DOMAIN ts : IsShared(ts[m]) /\ ts[m].name \in DOMAIN s
    THEN s
    ELSE LET keep(name) ==
                 {a \in DOMAIN s[name] :
                     ~\E m \in DOMAIN ts :
                         IsShared(ts[m]) /\ ts[m].name = name /\ ts[m].arg = a}
             names == {name \in DOMAIN s : keep(name) # {}}
         IN [name \in names |-> [a \in keep(name) |-> s[name][a]]]
LOCAL Settled(t) ==
    /\ t.name \in DOMAIN settled
    /\ t.arg \in DOMAIN settled[t.name]
LOCAL HasSettledIn(st, waits) ==
    \E name \in DOMAIN waits :
        name \in DOMAIN st /\ waits[name] \cap DOMAIN st[name] # {}
LOCAL HasSettled(waits) == HasSettledIn(settled, waits)
LOCAL Unblock(plainUnblocks, nextSettled, nextTree) ==
    IF ~blocked.on THEN blocked
    ELSE IF blocked.waits = EmptyTree
         THEN IF plainUnblocks THEN NotBlocked ELSE blocked
         ELSE IF HasSettledIn(nextSettled, blocked.waits) \/ nextTree # tree
              THEN NotBlocked ELSE blocked

----------------------------------------------------------------------------
(* Steps *)

LOCAL PendingLane(t, lane) ==
    \E p \in DOMAIN t : ~t[p].hidden /\ \E n \in DOMAIN t[p].q : t[p].q[n].lane = lane

\* Nothing caught an error: React removes the whole tree.
LOCAL Fail(walk, lanes, base, entries) ==
    LET drop(kind) == IF status = "new" THEN <<>>
                      ELSE Committer!Drop(tree, RootPath, kind)
        seeded == [base EXCEPT !.tree = EmptyTree, !.world = walk.world,
                               !.tasks = walk.tasks,
                               !.refs = Committer!KeepClasses(walk.refs, tree, EmptyTree),
                               !.eventListeners = walk.eventListeners,
                               !.settled = walk.settled, !.log = Log(entries)]
        s == Committer!RunOps(seeded, drop("layout"), "sync")
    IN /\ tree' = EmptyTree
       /\ world' = s.world
       /\ tasks' = s.tasks
       /\ refs' = s.refs
       /\ eventListeners' = s.eventListeners
       /\ log' = s.log
       /\ gens' = walk.gens
       /\ passive' = drop("passive")
       /\ flushNow' = ("sync" \in lanes)
       /\ blocked' = NotBlocked
       /\ settled' = DropSettled(s.settled, s.tasks)
       /\ status' = "unmounted"

\* A walk in which a component threw is rendered once more from the start,
\* before React gives in and commits. (DoRender has done it with all lanes.)
LOCAL Commit(walk, lanes, base) ==
    LET entries == IF walk.errored THEN walk.log \o walk.log ELSE walk.log
    IN IF walk.err THEN Fail(walk, lanes, base, entries) ELSE
    LET new == walk.nodes
        \* A first commit has nothing to clean up, and still has insertion
        \* effects to set up: Cleanups lists those.
        ops(kind) == Committer!Cleanups(tree, new, RootPath, kind)
        recoverable ==
            IF ~(walk.mismatch \/ walk.recovered # {}) THEN <<>>
            ELSE <<[run |-> "recoverable", type |-> new[RootPath].type,
                    ctx |-> [self |-> [path |-> RootPath, gen |-> new[RootPath].gen],
                             parent |-> new[RootPath].parent, root |-> new[RootPath].root,
                             props |-> new[RootPath].el.props,
                             state |-> new[RootPath].state]]>>
        passives == ops("passive") \o Committer!Setups(new, RootPath, "passive")
        replay == IF StrictMode THEN Committer!StrictOps(tree, new, walk.noReplay) ELSE <<>>
        \* React 18 replays at the end of a commit that has no passive effect
        \* to run and deletes nothing, so what the replay updates is urgent.
        atOnce == /\ ReactMajor = 18
                  /\ passives = <<>>
                  /\ \A p \in DOMAIN tree : Committer!Survives(tree, new, p)
        layout == Committer!Events(new, RootPath)
                  \o ops("layout") \o Committer!Setups(new, RootPath, "layout")
                  \o recoverable
                  \o (IF atOnce THEN replay ELSE <<>>)
        later == passives
                 \o (IF atOnce THEN <<>> ELSE replay)
                 \o (IF walk.prerenders = <<>> THEN <<>>
                     ELSE <<[run |-> "renders", jobs |-> walk.prerenders]>>)
        seeded == [base EXCEPT !.tree = new, !.world = walk.world,
                               !.tasks = walk.tasks,
                               !.refs = Committer!KeepClasses(walk.refs, tree, new),
                               !.eventListeners = walk.eventListeners,
                               !.settled = walk.settled,
                               !.log = Log(walk.before \o entries)]
        s == Committer!RunOps(seeded, layout, "sync")
    IN /\ tree' = Committer!Settle(s.tree)
       /\ world' = s.world
       /\ tasks' = s.tasks
       /\ refs' = s.refs
       /\ eventListeners' = s.eventListeners
       /\ log' = s.log
       /\ gens' = walk.gens
       /\ passive' = later
       /\ flushNow' = ("sync" \in lanes)
       \* A commit is a reason to try a waiting transition again.
       /\ blocked' = NotBlocked
       /\ settled' = DropSettled(s.settled, s.tasks)
       /\ status' = "mounted"

LOCAL CleanFrom(lanes, w, r, ts, st, ls) ==
    Renderer!RenderTree(Root, lanes, w, r, ts, st, ls, Renderer!NoCut)
LOCAL Clean(lanes) == CleanFrom(lanes, world, refs, tasks, settled, eventListeners)
LOCAL CleanRetry(paths) ==
    Renderer!RetryTree(Root, paths, world, refs, tasks, settled, eventListeners)
LOCAL CleanHydrate(paths) ==
    Renderer!HydrateTree(Root, paths, world, refs, tasks, settled, eventListeners, ServerWorld, Streams, "")
LOCAL CleanHydrateAtFrom(paths, lane, w, r, ts, st, ls) ==
    Renderer!HydrateTree(Root, paths, w, r, ts, st, ls, ServerWorld, Streams, lane)

(* React 19 holds transitions back while an async action is in flight; the *)
(* catch-up of a deferred value is not one.                                *)
LOCAL Held == ReactMajor >= 19 /\ \E n \in DOMAIN tasks : tasks[n].action

\* When a component threw, React renders once more with every pending lane,
\* not only the lanes that failed.
LOCAL RetryLanes(failed) ==
    LET all == failed \cup {l \in {"sync", "default", "transition"} : PendingLane(tree, l)}
    IN all \cup (IF "transition" \in all /\ Held THEN {"held"} ELSE {})

LOCAL DoRender(attempted) ==
    LET first == Clean(attempted)
        lanes == IF first.errored THEN RetryLanes(attempted) ELSE attempted
        \* The log has both renders; Commit has nothing left to repeat.
        walk == [IF first.errored
                 THEN [CleanFrom(lanes, first.world, first.refs, first.tasks,
                                 first.settled, first.eventListeners)
                       EXCEPT !.log = first.log \o @]
                 ELSE first
                 EXCEPT !.errored = FALSE]
        stale == /\ "transition" \in lanes /\ ~walk.abort /\ ~walk.err
                 /\ \E p \in DOMAIN walk.nodes :
                       Committer!Stale(p, walk.nodes[p], walk.world, walk.refs)
        redo == CleanFrom(lanes, walk.world, walk.refs, walk.tasks,
                          walk.settled, walk.eventListeners)
        done == IF stale THEN [redo EXCEPT !.log = walk.log \o @] ELSE walk
    IN IF walk.hydrateFirst # {} THEN
           LET hwalk == CleanHydrateAtFrom(walk.hydrateFirst, Renderer!BumpedLane(lanes),
                                           walk.world, walk.refs, walk.tasks,
                                           walk.settled, walk.eventListeners)
           IN IF /\ hwalk.errored
                 /\ Assert(FALSE, "A component that throws is not modelled under Hydrate")
              THEN FALSE
              ELSE Commit([hwalk EXCEPT !.before = walk.log], {}, State(tree, world, tasks, log))
       ELSE IF walk.abort \/ walk.delay
       THEN /\ blocked' = [on |-> TRUE, waits |-> walk.waits]
            /\ log' = Log(walk.log)
            /\ tree' = IF walk.world = world /\ walk.refs = refs THEN tree
                       ELSE Committer!Notify(tree, walk.world, walk.refs)
            /\ world' = walk.world
            /\ tasks' = walk.tasks
            /\ refs' = walk.refs
            /\ eventListeners' = walk.eventListeners
            /\ settled' = DropSettled(walk.settled, walk.tasks)
            /\ UNCHANGED <<gens, passive, flushNow, status>>
       ELSE Commit(done, lanes, State(tree, world, tasks, log))

LOCAL DoRenderRetry(paths) ==
    Commit(CleanRetry(paths), {}, State(tree, world, tasks, log))

LOCAL FlushPassive ==
    /\ passive # <<>>
    /\ LET ops == SelectSeq(passive, LAMBDA op : op.run # "renders")
           pre == SelectSeq(passive, LAMBDA op : op.run = "renders")
           s0 == Committer!RunOps(State(tree, world, tasks, log), ops, "default")
           p == IF pre = <<>> THEN [world |-> s0.world, refs |-> s0.refs,
                                    tasks |-> s0.tasks, settled |-> s0.settled,
                                    eventListeners |-> s0.eventListeners, log |-> <<>>]
                ELSE Renderer!Prerender(pre[1].jobs, s0.world, s0.refs, s0.tasks,
                                        s0.settled, s0.eventListeners)
           nextTree == IF p.world = s0.world /\ p.refs = s0.refs THEN s0.tree
                       ELSE Committer!Notify(s0.tree, p.world, p.refs)
       IN /\ tree' = nextTree
          /\ world' = p.world
          /\ tasks' = p.tasks
          /\ refs' = p.refs
          /\ eventListeners' = p.eventListeners
          /\ log' = IF Trace THEN s0.log \o p.log ELSE s0.log
          /\ settled' = DropSettled(p.settled, p.tasks)
          /\ blocked' = Unblock(FALSE, settled', tree')
    /\ passive' = <<>>
    /\ flushNow' = FALSE
    /\ UNCHANGED <<gens, status>>

\* A hidden Activity has something to render.
LOCAL HiddenWork ==
    \E p \in DOMAIN tree :
        /\ tree[p].type = "$activity" /\ ~tree[p].off
        /\ tree[p].el.props.mode = "hidden"
        /\ \/ tree[p].owed # ""
           \/ \E c \in DOMAIN tree :
                 /\ Renderer!Below(p, c)
                 /\ \E n \in DOMAIN tree[c].q : tree[c].q[n].lane # "transition" \/ ~Held

LOCAL TransitionReady ==
    /\ PendingLane(tree, "transition")
    /\ Held => \E p \in DOMAIN tree : ~tree[p].hidden /\ \E n \in DOMAIN tree[p].q :
                   tree[p].q[n].lane = "transition" /\ tree[p].q[n].hook = "$deferred"

LOCAL TransitionLanes == {"transition"} \cup (IF Held THEN {"held"} ELSE {})

(* What is hidden renders only when React has no other update pending, not *)
(* even a transition that waits.                                           *)
LOCAL HiddenLanes == {"offscreen"} \cup (IF Held THEN {"held"} ELSE {})

\* The server's render is logged, then "hydrate", then the client's.
LOCAL HydrateRoot ==
    LET server == Renderer!ServerRender(Root, ServerWorld)
    IN IF /\ server.errored
          /\ Assert(FALSE, "A component that throws is not modelled under Hydrate")
       THEN FALSE
       ELSE IF /\ server.susp
               /\ Assert(FALSE, "A component suspended outside Suspense in server rendering")
       THEN FALSE
       ELSE LET first == Renderer!HydrationRender(Root, world, refs, tasks, settled, eventListeners,
                                                  ServerWorld, server.nodes, Streams)
                differs == Renderer!Html(server.nodes, RootPath)
                               # Renderer!Html(first.nodes, RootPath)
                client == IF differs
                          THEN CleanFrom({"default"}, first.world, first.refs, first.tasks,
                                         first.settled, first.eventListeners)
                          ELSE first
            IN IF /\ first.errored \/ client.errored
                  /\ Assert(FALSE, "A component that throws is not modelled under Hydrate")
               THEN FALSE ELSE
               Commit([client EXCEPT
                          !.mismatch = differs,
                          !.before = server.log \o <<[e |-> "hydrate", c |-> "", k |-> ""]>>],
                      {"default"}, State(tree, world, tasks, log))

LOCAL Mount ==
    /\ status = "new"
    /\ IF Hydrates THEN HydrateRoot ELSE DoRender({"default"})

LOCAL CanRetryAt(p) ==
    /\ tree[p].showing = "fallback"
    /\ ~tree[p].hidden
    /\ IF tree[p].waits = EmptyTree
       THEN CleanRetry({p}).nodes[p].showing = "content"
       ELSE /\ HasSettled(tree[p].waits)
            /\ LET walk == CleanRetry({p})
               IN \/ walk.err
                  \/ p \notin DOMAIN walk.nodes
                  \/ walk.nodes[p].showing = "content"
                  \/ walk.nodes[p].waits # tree[p].waits

LOCAL RetryTargets == {p \in DOMAIN tree : CanRetryAt(p)}

\* Suspense retries when what its content waited for is there.
LOCAL CanRetry ==
    /\ status = "mounted"
    /\ passive = <<>>
    /\ RetryTargets # {}

LOCAL Retry == CanRetry /\ DoRenderRetry(RetryTargets)

LOCAL CanHydrateAt(p) ==
    /\ tree[p].type = "$suspense"
    /\ tree[p].showing = "dehydrated"
    /\ ~tree[p].hidden
    /\ \/ tree[p].ssr = "aborted"
       \/ /\ tree[p].ssr = "ready"
          /\ IF ~tree[p].ssrTried THEN TRUE
             ELSE IF tree[p].waits = EmptyTree
             THEN CleanHydrate({p}).nodes[p].showing # "dehydrated"
             ELSE /\ HasSettled(tree[p].waits)
                  /\ LET walk == CleanHydrate({p})
                     IN \/ walk.err
                        \/ p \notin DOMAIN walk.nodes
                        \/ walk.nodes[p].showing # "dehydrated"
                        \/ walk.nodes[p].waits # tree[p].waits

LOCAL HydrateTargets ==
    IF ~Hydrates THEN {} ELSE {p \in DOMAIN tree : CanHydrateAt(p)}

LOCAL BumpedHydrateTargets == {p \in HydrateTargets : tree[p].ssrLane # ""}

LOCAL CanHydrate ==
    /\ status = "mounted"
    /\ passive = <<>>
    /\ ~PendingLane(tree, "sync")
    /\ ~PendingLane(tree, "default")
    /\ HydrateTargets # {}
    /\ (TransitionReady /\ ~blocked.on) => BumpedHydrateTargets # {}

LOCAL HydrateSuspense ==
    /\ CanHydrate
    /\ LET targets == IF TransitionReady /\ ~blocked.on
                      THEN BumpedHydrateTargets ELSE HydrateTargets
           walk == CleanHydrate(targets)
       IN IF /\ walk.errored
             /\ Assert(FALSE, "A component that throws is not modelled under Hydrate")
          THEN FALSE
          ELSE Commit(walk, {}, State(tree, world, tasks, log))

LOCAL HiddenReady ==
    /\ ~PendingLane(tree, "sync")
    /\ ~PendingLane(tree, "default")
    /\ ~PendingLane(tree, "transition")
    /\ ~CanRetry
    /\ ~CanHydrate
    /\ HiddenWork

\* The highest priority with work, rendered once no effects are pending.
LOCAL RenderPending ==
    /\ status = "mounted"
    /\ passive = <<>>
    \* React 19 renders pending default updates along with the sync ones.
    /\ \/ /\ PendingLane(tree, "sync")
          /\ DoRender(IF ReactMajor = 18 THEN {"sync"} ELSE {"sync", "default"})
       \/ /\ ~PendingLane(tree, "sync")
          /\ PendingLane(tree, "default")
          /\ DoRender({"default"})
       \/ /\ ~PendingLane(tree, "sync")
          /\ ~PendingLane(tree, "default")
          /\ TransitionReady
          /\ ~blocked.on
          /\ ~CanHydrate
          /\ DoRender(TransitionLanes)
       \/ /\ HiddenReady
          /\ DoRender(HiddenLanes)

LOCAL Urgent ==
    \/ resume # <<>>
    \/ status = "mounted" /\ (PendingLane(tree, "sync") \/ (passive # <<>> /\ flushNow))

\* What a handler or a task does: flush, or what is left when it returns.
LOCAL Flushed(before, result, type, ctx, lane) ==
    LET s == Committer!Absorb(before, Unflushed(result), type, ctx,
                              IF Flushes(result) THEN "sync" ELSE lane)
    IN /\ tree' = s.tree
       /\ world' = s.world
       /\ tasks' = s.tasks
       /\ refs' = s.refs
       /\ eventListeners' = s.eventListeners
       /\ settled' = DropSettled(s.settled, s.tasks)
       /\ resume' = IF Flushes(result)
                    \* live: whether there was a tree to flush.
                    THEN <<[type |-> type, ctx |-> ctx, lane |-> lane,
                            live |-> status = "mounted",
                            then |-> result["$flush"]]>>
                    ELSE <<>>

\* flushSync has returned: the rest of its handler runs.
LOCAL Resume ==
    LET r == Head(resume)
        before == State(tree, world, tasks, log)
        result == Committer!Call(before, r.type, <<"flushed", r.then>>, r.ctx)
    IN /\ resume # <<>>
       \* React 18 throws out of flushSync what nothing caught, so the rest
       \* of the handler is skipped. React 19 reports it and returns.
       /\ IF ReactMajor = 18 /\ r.live /\ status = "unmounted"
          THEN resume' = <<>> /\ UNCHANGED <<tree, world, tasks, refs, eventListeners, settled, blocked>>
          ELSE /\ Flushed(before, result, r.type, r.ctx, r.lane)
               /\ blocked' = Unblock(FALSE, settled', tree')
       /\ UNCHANGED <<gens, passive, flushNow, status, log>>

LOCAL PassiveFirst == passive # <<>> /\ (flushNow \/ PendingLane(tree, "sync"))

LOCAL Microtasks ==
    {n \in DOMAIN tasks :
        IsMicrotask(tasks[n]) \/ (IsAwait(tasks[n]) /\ Settled(tasks[n]))}

\* The outside waits for React's synchronous work and for microtasks.
LOCAL Busy == Urgent \/ Microtasks # {}

\* What runs before a microtask: it is part of the JavaScript that queued it.
LOCAL Synchronous ==
    \/ resume # <<>>
    \/ passive # <<>> /\ flushNow
    \/ status = "mounted" /\ PendingLane(tree, "sync")

LOCAL NodeCtx(path) ==
    LET node == tree[path]
        base == [self |-> [path |-> path, gen |-> node.gen],
                 parent |-> node.parent, root |-> node.root,
                 props |-> node.el.props, state |-> node.state]
    IN IF "$context" \in DOMAIN node.deps
       THEN Put(base, "context", node.deps["$context"])
       ELSE base

LOCAL LiveCtx(path) ==
    NodeCtx(path) @@ [refs |-> Committer!RefsOf(refs, [path |-> path, gen |-> tree[path].gen])]

\* The events currently offered by the visible instance at `p`.
EventsOf(p) ==
    IF p \notin DOMAIN tree \/ tree[p].hidden THEN {}
    ELSE LET node == tree[p]
         IN IF node.eventFn = <<>> THEN node.events
            ELSE node.events \cup Apply(node.eventFn[1], world, LiveCtx(p))

\* A sequence of DOM events is in flight: the browser does nothing else.
LOCAL Sequencing == \E n \in DOMAIN tasks : IsDomEvents(tasks[n])

\* The n-th task runs with `action`.
LOCAL RunTask(n, action) ==
    /\ LET task == tasks[n]
           rest == SubSeq(tasks, 1, n - 1) \o SubSeq(tasks, n + 1, Len(tasks))
           recorded == RecordSettled(task, action)
           before == [State(tree, world, rest, log) EXCEPT !.settled = recorded]
       IN IF "silent" \in DOMAIN task
          THEN /\ tasks' = rest
               /\ settled' = DropSettled(recorded, rest)
               /\ UNCHANGED <<tree, world, refs, eventListeners, resume>>
          ELSE LET result == Committer!Call(before, task.type, action, task.ctx)
                   done == IF task.pending = "" THEN [s |-> before, result |-> result]
                           ELSE Committer!FinishAction(before, task, result)
               IN Flushed(done.s, done.result, task.type, task.ctx, "default")
    /\ blocked' = Unblock(TRUE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, clock>>

\* A posted message is delivered to its receiving instance (or dropped if gone).
LOCAL RunMessage(n) ==
    /\ LET task == tasks[n]
           rest == SubSeq(tasks, 1, n - 1) \o SubSeq(tasks, n + 1, Len(tasks))
           before == State(tree, world, rest, log)
       IN IF ~Committer!Alive(tree, task.to)
          THEN /\ tasks' = rest
               /\ UNCHANGED <<tree, world, refs, eventListeners, resume, settled, blocked>>
          ELSE LET node == tree[task.to.path]
                   rctx == NodeCtx(task.to.path)
                   result == Committer!Call(before, node.type,
                                            <<"message", task.name, task.arg>>, rctx)
               IN /\ Flushed(before, result, node.type, rctx, "default")
                  /\ blocked' = Unblock(TRUE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, clock>>

\* The first step of the n-th task is delivered: the handler runs if its
\* instance offers it, and the rest of the steps stay in the task.
LOCAL RunDomEvent(n) ==
    /\ LET task == tasks[n]
           step == Head(task.events)
           left == Tail(task.events)
           rest == IF left = <<>>
                   THEN SubSeq(tasks, 1, n - 1) \o SubSeq(tasks, n + 1, Len(tasks))
                   ELSE [tasks EXCEPT ![n].events = left]
           before == State(tree, world, rest, log)
           offered == /\ status = "mounted"
                      /\ Committer!Alive(tree, step.to)
                      /\ step.event \in EventsOf(step.to.path)
       IN IF ~offered
          THEN /\ tasks' = rest
               /\ UNCHANGED <<tree, world, refs, eventListeners, resume, settled, blocked>>
          ELSE LET node == tree[step.to.path]
                   ctx == NodeCtx(step.to.path)
                   result == Committer!Call(before, node.type, <<"event", step.event>>, ctx)
               IN /\ Flushed(before, result, node.type, ctx, "sync")
                  /\ blocked' = Unblock(FALSE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, clock>>

\* The n-th task finishes (once per outcome, if it has outcomes).
LOCAL Finish(n) ==
    LET task == tasks[n]
    IN IF IsDomEvents(task)
       THEN RunDomEvent(n)
       ELSE IF IsMessage(task)
       THEN RunMessage(n)
       ELSE IF task.pending # ""
       THEN RunTask(n, <<"action", task.name, task.arg[1], task.arg[2]>>)
       ELSE IF IsAwait(task)
       THEN LET entry == settled[task.name][task.arg]
            IN RunTask(n, IF "outcome" \in DOMAIN entry
                          THEN <<"task", task.name, task.arg, entry.outcome>>
                          ELSE <<"task", task.name, task.arg>>)
       ELSE IF "outcomes" \in DOMAIN task
       THEN /\ Assert(task.outcomes # {},
                      "WithOutcomes needs at least one outcome")
            /\ \E outcome \in task.outcomes :
                  RunTask(n, <<"task", task.name, task.arg, outcome>>)
       ELSE RunTask(n, <<"task", task.name, task.arg>>)

LOCAL RunMicrotask ==
    \/ Finish(CHOOSE n \in Microtasks : \A m \in Microtasks : n <= m)
    \* React 18's scheduler runs the passive effects of a default render in
    \* the same macrotask, unless the render took long: both orders happen.
    \/ ReactMajor = 18 /\ FlushPassive /\ UNCHANGED resume

\* What React does by itself. During a flushSync it does only synchronous
\* work, and no retry or transition.
Internal ==
    /\ UNCHANGED clock
    /\ IF Microtasks # {} /\ ~Synchronous THEN RunMicrotask
       ELSE \* A task from before the first render can call flushSync: the render
            \* waits for the rest of it.
            \/ resume = <<>> /\ Mount /\ UNCHANGED resume
            \/ IF resume = <<>>
               THEN /\ IF PassiveFirst THEN FlushPassive
                       ELSE FlushPassive \/ RenderPending \/ Retry \/ HydrateSuspense
                    /\ UNCHANGED resume
               ELSE IF PassiveFirst THEN FlushPassive /\ UNCHANGED resume
               ELSE IF status = "mounted" /\ PendingLane(tree, "sync")
               THEN RenderPending /\ UNCHANGED resume
               ELSE Resume

(* What an Env result, or a task of the world, runs as: it has no          *)
(* instance, so its tasks belong to the world.                             *)
LOCAL Outsider == "$world"
LOCAL OutsideCtx ==
    [self |-> NoInstance, parent |-> NoInstance, root |-> NoInstance,
     props |-> NoProps, state |-> NoProps]

\* The state after an Env result applied onto `base` (merging changed record
\* fields of `result.world` when `base.world` already differs from `world`).
LOCAL OutsideFrom(base, result) ==
    LET mergedWorld == IF base.world = world THEN result.world
                       ELSE LET changed == {k \in DOMAIN result.world :
                                               result.world[k] # world[k]}
                            IN [k \in DOMAIN base.world |->
                                    IF k \in changed THEN result.world[k] ELSE base.world[k]]
        mine == [result EXCEPT !.world = mergedWorld,
                    !.updates =
                        [n \in DOMAIN @ |->
                            IF @[n].fn = "$emit" THEN [@[n] EXCEPT !.from = "world"]
                            ELSE @[n]]]
        lane == IF "discrete" \in DOMAIN result THEN "sync" ELSE "default"
        s == Committer!Absorb(base, mine, Outsider, OutsideCtx, lane)
    IN [s EXCEPT !.tree = Committer!Notify(@, s.world, s.refs)]

LOCAL Outside(result) == OutsideFrom(State(tree, world, tasks, log), result)

\* The tree without the updates that no one hears of.
LOCAL Unstale(t) == [p \in DOMAIN t |-> [t[p] EXCEPT !.stale = {}]]

\* Carry dropped updates made mid-render into the tree Commit builds.
LOCAL CarryStale(nodes, heard) ==
    [p \in DOMAIN nodes |->
        IF p \in DOMAIN heard /\ nodes[p].gen = heard[p].gen
        THEN [nodes[p] EXCEPT !.stale = @ \cup (heard[p].stale \ tree[p].stale)]
        ELSE nodes[p]]

(* A transition's render yields between components, and the world can      *)
(* change then: `result` is what happens, after the render of a component  *)
(* whose node (its type and key) `At` accepts. If someone hears of it, the render is given up  *)
(* for the urgent one. If not, what renders later reads the new world, so  *)
(* that the screen can tear; useSyncExternalStore notices and React        *)
(* renders everything again at once. Not inside Suspense.                  *)
Tear(result, At(_)) ==
    /\ ~QuietEvents
    /\ ~Sequencing
    /\ UNCHANGED clock
    /\ resume = <<>>
    /\ UNCHANGED resume
    /\ Microtasks = {}
    /\ status = "mounted"
    /\ passive = <<>>
    /\ ~PendingLane(tree, "sync") /\ ~PendingLane(tree, "default")
    /\ TransitionReady
    /\ ~blocked.on
    /\ LET clean == Clean(TransitionLanes)
           outer == Outside(result)
       IN /\ outer.world # world
          /\ ~clean.abort
          /\ \E n \in DOMAIN clean.order :
                LET at == clean.order[n]
                    stopCut == [at |-> at, stop |-> TRUE]
                    pre == Renderer!RenderTree(Root, TransitionLanes, world, refs,
                                               tasks, settled, eventListeners, stopCut)
                    preState == [tree |-> IF pre.world = world /\ pre.refs = refs THEN tree
                                          ELSE Committer!Notify(tree, pre.world, pre.refs),
                                 world |-> pre.world, tasks |-> pre.tasks,
                                 refs |-> pre.refs, eventListeners |-> pre.eventListeners,
                                 log |-> log, settled |-> pre.settled]
                    heard == OutsideFrom(preState, result)
                    cut == [at |-> at, stop |-> FALSE,
                            world |-> heard.world, refs |-> heard.refs,
                            tasks |-> heard.tasks, settled |-> heard.settled,
                            eventListeners |-> heard.eventListeners]
                    walk == Renderer!RenderTree(Root, TransitionLanes, world, refs,
                                                tasks, settled, eventListeners, cut)
                    redo == Renderer!RenderTree(Root, TransitionLanes,
                                                walk.world, walk.refs, walk.tasks,
                                                walk.settled, walk.eventListeners,
                                                Renderer!NoCut)
                    stale == \E p \in DOMAIN walk.nodes :
                                 Committer!Stale(p, walk.nodes[p], walk.world, walk.refs)
                IN /\ n < Len(clean.order)
                   /\ At(clean.nodes[at])
                   /\ IF Unstale(heard.tree) # Unstale(tree)
                      THEN /\ tree' = heard.tree
                           /\ world' = heard.world
                           /\ tasks' = heard.tasks
                           /\ refs' = heard.refs
                           /\ eventListeners' = heard.eventListeners
                           /\ log' = Log(pre.log)
                           /\ settled' = DropSettled(heard.settled, heard.tasks)
                           /\ UNCHANGED <<gens, passive, flushNow, blocked, status>>
                      ELSE LET done == IF stale THEN [redo EXCEPT !.log = walk.log \o @] ELSE walk
                           IN Commit([done EXCEPT !.nodes = CarryStale(@, heard.tree)],
                                     {"transition"}, heard)

----------------------------------------------------------------------------
(* What happens outside React: it waits while React has synchronous work.  *)

\* React has nothing left to do by itself.
Quiescent ==
    /\ status # "new"
    /\ passive = <<>>
    /\ resume = <<>>
    /\ Microtasks = {}
    /\ status = "mounted" =>
          /\ ~PendingLane(tree, "sync")
          /\ ~PendingLane(tree, "default")
          /\ TransitionReady => blocked.on
          /\ ~CanRetry
          /\ ~CanHydrate
          /\ ~HiddenReady

EventReady == ~Busy /\ (QuietEvents => Quiescent)

\* The handler `event` of the instance at `path`: a discrete event.
Dispatch(path, event) ==
    /\ status = "mounted"
    /\ EventReady
    /\ ~Sequencing
    /\ path \in DOMAIN tree
    /\ ~tree[path].hidden
    /\ event \in EventsOf(path)
    /\ LET node == tree[path]
           ctx == NodeCtx(path)
           result == Committer!Call(State(tree, world, tasks, log),
                                    node.type, <<"event", event>>, ctx)
       IN Flushed(State(tree, world, tasks, log), result, node.type, ctx, "sync")
    /\ blocked' = Unblock(FALSE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, clock>>

\* The form at `path` is submitted.
SubmitForm(path) ==
    /\ status = "mounted"
    /\ EventReady
    /\ ~Sequencing
    /\ path \in DOMAIN tree
    /\ tree[path].type = "$form"
    /\ ~tree[path].hidden
    /\ LET form == tree[path].el.props
           self == [path |-> path, gen |-> tree[path].gen]
           before == State(tree, world, tasks, log)
           result == Committer!Call(before, form.owner, <<"submit", form.form>>, form.ctx)
           \* data tells one submit from the next, and is 0 when idle again.
           started == StartTransition(self, "pending", result.updates)
           sent == [result EXCEPT !.updates =
                        <<Set(self, "data", tree[path].state.data + 1),
                          Transition(Set(self, "data", 0))>> \o started]
           s == Committer!Absorb(before, sent, form.owner, form.ctx, "sync")
       IN /\ tree' = s.tree
          /\ world' = s.world
          /\ tasks' = s.tasks
          /\ refs' = s.refs
          /\ eventListeners' = s.eventListeners
          /\ settled' = DropSettled(s.settled, s.tasks)
          /\ blocked' = Unblock(FALSE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, resume, clock>>

LOCAL Timers == {n \in DOMAIN tasks : IsTimer(tasks[n])}

\* A timer finishes when it is due, the earliest due first. See also
\* InOrder and WhenQuiescent.
LOCAL Ready(n) ==
    /\ IsTimer(tasks[n]) =>
          /\ tasks[n].left <= 0
          /\ \A m \in Timers :
                \/ tasks[n].left < tasks[m].left
                \/ tasks[n].left = tasks[m].left /\ n <= m
    /\ "fifo" \in DOMAIN tasks[n] /\ ~IsTimer(tasks[n]) =>
          \A m \in 1..(n - 1) :
              ("fifo" \in DOMAIN tasks[m] /\ ~IsTimer(tasks[m])) =>
                  tasks[m].name # tasks[n].name
    /\ IsMessage(tasks[n]) =>
          \A m \in 1..(n - 1) :
              IsMessage(tasks[m]) =>
                  ~(tasks[m].name = tasks[n].name
                    /\ tasks[m].ctx.self = tasks[n].ctx.self
                    /\ tasks[m].to = tasks[n].to)
    /\ "idle" \in DOMAIN tasks[n] => Quiescent
    \* While a sequence of DOM events is in flight, only it goes on.
    /\ Sequencing =>
          /\ IsDomEvents(tasks[n])
          /\ \A m \in 1..(n - 1) : ~IsDomEvents(tasks[m])

\* The n-th task finishes.
FinishTask(n) ==
    /\ ~Busy
    /\ n \in DOMAIN tasks
    /\ ~IsAwait(tasks[n])
    /\ Ready(n)
    /\ Finish(n)

\* The world changes by itself: `result` is one of those Env offers.
Happen(result) ==
    /\ status # "new"
    /\ EventReady
    /\ ~Sequencing
    /\ UNCHANGED resume
    /\ LET s == Outside(result)
       IN /\ tree' = s.tree
          /\ world' = s.world
          /\ tasks' = s.tasks
          /\ refs' = s.refs
          /\ eventListeners' = s.eventListeners
          /\ settled' = DropSettled(s.settled, s.tasks)
          /\ blocked' = Unblock(TRUE, settled', tree')
    /\ UNCHANGED <<gens, passive, flushNow, status, log, clock>>

External == \E result \in Env(world) : Happen(result)

\* root.unmount()
Unmount ==
    /\ status = "mounted"
    /\ ~Sequencing
    /\ ~Busy
    /\ passive = <<>>
    /\ LET layout == Committer!Drop(tree, RootPath, "layout")
           s == Committer!RunOps([State(EmptyTree, world, tasks, log) EXCEPT
                                      !.refs = Committer!KeepClasses(refs, tree, EmptyTree)],
                                 layout, "sync")
       IN /\ tree' = EmptyTree
          /\ world' = s.world
          /\ tasks' = s.tasks
          /\ refs' = s.refs
          /\ eventListeners' = s.eventListeners
          /\ log' = s.log
          /\ settled' = DropSettled(s.settled, s.tasks)
    /\ passive' = Committer!Drop(tree, RootPath, "passive")
    /\ flushNow' = TRUE
    /\ status' = "unmounted"
    /\ UNCHANGED <<gens, blocked, resume, clock>>

----------------------------------------------------------------------------
(* Time passes *)

\* A unit of time passes: every timer in flight comes that much closer.
Elapse ==
    /\ Timers # {}
    /\ ~Sequencing
    /\ \A n \in Timers : tasks[n].left > -tasks[n].slack
    /\ Clocked => clock < ClockNode[1].props.max
    /\ Quiescent
    /\ tasks' = [n \in DOMAIN tasks |->
                    IF IsTimer(tasks[n]) THEN [tasks[n] EXCEPT !.left = @ - 1]
                    ELSE tasks[n]]
    /\ clock' = IF Clocked THEN clock + 1 ELSE clock
    /\ UNCHANGED <<tree, gens, world, refs, eventListeners, passive, flushNow, blocked,
                  status, log, resume, settled>>

----------------------------------------------------------------------------
Init ==
    /\ tree = EmptyTree
    /\ gens = EmptyTree
    /\ world = InitialWorld
    /\ tasks = IF Started
               THEN Committer!Tasks(OutsideCtx, Outsider, TasksNode[1].props.tasks)
               ELSE <<>>
    /\ refs = EmptyTree
    /\ eventListeners = <<>>
    /\ passive = <<>>
    /\ flushNow = FALSE
    /\ blocked = NotBlocked
    /\ status = "new"
    /\ log = <<>>
    /\ resume = <<>>
    /\ clock = 0
    /\ settled = EmptyTree

LOCAL StreamingBoundaries ==
    IF ~Streams THEN {}
    ELSE {p \in DOMAIN tree :
             /\ tree[p].type = "$suspense"
             /\ tree[p].showing = "dehydrated"
             /\ tree[p].ssr = "streaming"
             /\ ~tree[p].hidden}

\* The server finishes rendering the streaming Suspense boundary at `path`
\* using `serverWorld` and streams its HTML chunk to the browser.
StreamBoundary(path, serverWorld) ==
    /\ status = "mounted"
    /\ EventReady
    /\ ~Sequencing
    /\ path \in DOMAIN tree
    /\ tree[path].type = "$suspense"
    /\ tree[path].showing = "dehydrated"
    /\ tree[path].ssr = "streaming"
    /\ ~tree[path].hidden
    /\ LET res == Renderer!StreamRender(path, tree[path].el, tree[path].deps, serverWorld)
       IN IF /\ res.errored
             /\ Assert(FALSE, "A component that throws is not modelled under Hydrate")
          THEN FALSE
          ELSE /\ res.nodes[path].showing = "content"
               /\ tree' = [tree EXCEPT ![path].ssr = "ready",
                                       ![path].ssrTree = res.nodes,
                                       ![path].ssrTried = FALSE,
                                       ![path].ssrLane = ""]
               /\ log' = Log(res.log)
               /\ UNCHANGED <<gens, world, tasks, refs, eventListeners, passive,
                              flushNow, blocked, status, resume, clock, settled>>

Next ==
    \/ Internal
    \/ EventReady /\ \E p \in DOMAIN tree : \E e \in EventsOf(p) : Dispatch(p, e)
    \/ \E p \in DOMAIN tree : SubmitForm(p)
    \/ \E n \in DOMAIN tasks : FinishTask(n)
    \/ External
    \/ \E result \in Env(world) : Tear(result, LAMBDA p : TRUE)
    \/ \E p \in StreamingBoundaries : StreamBoundary(p, StreamWorld)
    \/ Elapse

Spec == Init /\ [][Next]_vars /\ WF_vars(Internal)

----------------------------------------------------------------------------
(* For properties *)

\* Every mount and every task in flight makes a new state, so a component that
\* remounts or refetches forever needs this as a CONSTRAINT.
Bounded(maxMounts, maxTasks) ==
    /\ \A p \in DOMAIN gens : gens[p] <= maxMounts
    /\ Len(tasks) <= maxTasks

\* The visible instances of a component.
Instances(type) == {p \in DOMAIN tree : tree[p].type = type /\ ~tree[p].hidden}
StateOf(p) == tree[p].state
PropsOf(p) == tree[p].el.props

\* ref.current of the instance at p as it is now, for a useRef(initial): what
\* ReadRef would give its handler. A remount starts at initial again.
RefOf(p, name, initial) ==
    LET self == [path |-> p, gen |-> tree[p].gen]
    IN IF self \in DOMAIN refs /\ name \in DOMAIN refs[self] THEN refs[self][name]
       ELSE initial

\* Attached listeners for `name` (in registration order), those on a target
\* `node` for `name`, or those of the instance at `p`.
Listeners(name) == SelectSeq(eventListeners, LAMBDA l : l.name = name)
ListenersOn(node, name) ==
    SelectSeq(eventListeners,
              LAMBDA l : l.name = name /\ "node" \in DOMAIN l /\ l.node = node)
ListenersOf(p) ==
    LET self == [path |-> p, gen |-> tree[p].gen]
    IN SelectSeq(eventListeners, LAMBDA l : l.ctx.self = self)

\* Fail the check when ReactMajor >= major, naming the removed API.
RemovedIn(major, api, value) ==
    IF Assert(ReactMajor < major,
              api \o " was removed in React " \o ToString(major)
              \o ": needs ReactMajor < " \o ToString(major))
    THEN value ELSE value

\* ReactDOM.findDOMNode(this): returns the first mounted DOM node ([path, gen]
\* or NoInstance) rendered by the component. Removed in React 19.
FindDOMNode(ctx) ==
    RemovedIn(19, "ReactDOM.findDOMNode", ctx.dom)
=============================================================================

---------------------------- MODULE ReactCommit -----------------------------
(***************************************************************************)
(* Internal to React: the commit phase. Which effects run, in what order,  *)
(* and what running them does.                                             *)
(***************************************************************************)
EXTENDS ReactElements, TLC

CONSTANTS ReactMajor, Trace, InitState(_, _), Do(_, _, _, _), Apply(_, _, _)

Queue == INSTANCE ReactQueue

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

RECURSIVE FoldSeq(_, _, _)
FoldSeq(Op(_, _), acc, s) ==
    IF s = <<>> THEN acc
    ELSE LET next == Op(acc, Head(s))
         \* next = next makes TLC work each step out now: a chain of pending
         \* ones overflows its stack over a long run of effects.
         IN IF next = next THEN FoldSeq(Op, next, Tail(s)) ELSE next

RECURSIVE Concat(_)
Concat(ss) == IF ss = <<>> THEN <<>> ELSE Head(ss) \o Concat(Tail(ss))

Trail(s, entry) == IF Trace THEN Append(s, entry) ELSE s

RootPath == <<[k |-> NoKey, i |-> 1]>>

----------------------------------------------------------------------------
(* Commit: from the committed tree and the rendered one, the effects to    *)
(* run, as operations. One kind of effect runs all its cleanups, then all  *)
(* its setups.                                                             *)

Survives(old, new, p) == p \in DOMAIN new /\ new[p].gen = old[p].gen

IsRef(fx) == fx.tag \in {"ref", "ref+cleanup"}

IsClass(type, props) == "$class" \in DOMAIN InitState(type, props)

Op(run, path, node, fx, ctx, deps) ==
    [run |-> run, kind |-> fx.kind, id |-> fx.id, deps |-> deps, ctx |-> ctx,
     tag |-> fx.tag, path |-> path,
     \* A ref callback is the code of the component that rendered the element.
     type |-> IF IsRef(fx) THEN node.el.props.owner ELSE node.type,
     key |-> IF IsRef(fx) THEN node.el.props.key ELSE node.key]

FxOps(path, node, kind, run, Keep(_), Ctx(_), Deps(_)) ==
    LET mine == SelectSeq(node.fx, LAMBDA f : f.kind = kind /\ Keep(f))
    IN [n \in 1..Len(mine) |-> Op(run, path, node, mine[n], Ctx(mine[n]), Deps(mine[n]))]

\* First mounted DOM node rendered by the subtree at `path`, or NoInstance.
RECURSIVE FirstDom(_, _)
RECURSIVE FirstDomOf(_, _)
FirstDomOf(t, kids) ==
    IF kids = <<>> THEN NoInstance
    ELSE LET d == FirstDom(t, Head(kids))
         IN IF d # NoInstance THEN d ELSE FirstDomOf(t, Tail(kids))

FirstDom(t, path) ==
    IF path \notin DOMAIN t \/ t[path].hidden THEN NoInstance
    ELSE LET node == t[path]
         IN IF node.type \in {"$host", "$text", "$form"}
            THEN [path |-> path, gen |-> node.gen]
            ELSE FirstDomOf(t, node.kids)

\* The cleanups of a subtree that goes away (gone), or that is hidden: parent
\* first. Insertion effects stay while hidden, and go with the layout effects:
\* in React 19 each component's before its layout effects, in React 18 in hook
\* order and, in what Suspense was hiding, not at all.
\* A step of the DOM, among the operations of the layout phase. See DomStep.
DomOp(how, path, placing) == [run |-> "dom", how |-> how, path |-> path, placing |-> placing]

IsDomNode(node) == node.type \in {"$host", "$text", "$form"}

\* top: no DOM node goes away around this one, so its own removal is a step.
RECURSIVE Subtree(_, _, _, _, _)
Subtree(old, path, kind, gone, top) ==
    LET node == old[path]
        inner == node.type = "$portal" \/ (top /\ ~IsDomNode(node))
        \* Under a hidden Activity only insertion effects are set up.
        on(f) == IF f.kind = "insertion"
                 THEN /\ gone /\ kind = "layout"
                      /\ ~(ReactMajor = 18 /\ node.hidden)
                 ELSE f.kind = kind /\ ~node.off /\ ~(node.hidden /\ kind = "layout")
        live == SelectSeq(node.fx, on)
        mine == IF ReactMajor = 18 THEN live
                ELSE SelectSeq(live, LAMBDA f : f.kind = "insertion")
                     \o SelectSeq(live, LAMBDA f : f.kind # "insertion")
    IN [n \in 1..Len(mine) |->
            LET op == Op("cleanup", path, node, mine[n], mine[n].ctx, mine[n].deps)
            IN IF kind = "layout" /\ ~IsRef(mine[n])
               THEN ("dom" :> FirstDom(old, path)) @@ op
               ELSE op]
       \o Concat([n \in 1..Len(node.kids) |->
                      Subtree(old, node.kids[n], kind, gone, inner)])
       \o IF gone /\ top /\ kind = "layout" /\ IsDomNode(node)
          THEN <<DomOp("remove", path, {})>> ELSE <<>>

Drop(old, path, kind) == Subtree(old, path, kind, TRUE, TRUE)

\* The kids of a node that React inserts or moves: the new ones, and each that
\* was before one that is now ahead of it.
RECURSIVE Placed(_, _, _, _)
Placed(was, now, i, last) ==
    IF i > Len(now) THEN {}
    ELSE LET at == {n \in DOMAIN was : was[n] = now[i]}
             n == IF at = {} THEN 0 ELSE CHOOSE n \in at : TRUE
         IN IF n <= last THEN {now[i]} \cup Placed(was, now, i + 1, last)
            ELSE Placed(was, now, i + 1, n)

(* dom says that the DOM has to be kept up to date; place, that this one  *)
(* is inserted or moved here, placing being those of its siblings.        *)
RECURSIVE Cleanups(_, _, _, _, _, _)
Cleanups(old, new, path, kind, dom, place) ==
    LET node == new[path]
        known == path \in DOMAIN old /\ old[path].gen = node.gen
        steps == dom /\ kind = "layout"
        \* What is new is inserted whole: nothing below it is placed by itself.
        placed == IF ~steps \/ ~known THEN {}
                  ELSE Placed(SelectSeq(old[path].kids, LAMBDA c : Survives(old, new, c)),
                              node.kids, 1, 0)
        removed == IF ~known THEN <<>>
                   ELSE SelectSeq(old[path].kids, LAMBDA c : ~Survives(old, new, c))
        \* A boundary removes its fallback before what goes from its content.
        fallback(c) == \E m \in DOMAIN old[path].fallback : old[path].fallback[m] = c
        gone == IF node.type # "$suspense" THEN removed
                ELSE SelectSeq(removed, fallback)
                     \o SelectSeq(removed, LAMBDA c : ~fallback(c))
        deleted == Concat([n \in 1..Len(gone) |-> Drop(old, gone[n], kind)])
        \* Content that Suspense now hides loses its layout effects, parent first,
        \* and content that an Activity hides its passive effects too.
        hides == SelectSeq(node.kids, LAMBDA c :
                    /\ c \in DOMAIN old /\ old[c].gen = new[c].gen
                    /\ \/ /\ kind = "layout" /\ ~node.hidden /\ new[c].hidden
                          /\ ~old[c].hidden
                       \/ new[c].off /\ ~old[c].off /\ ~node.off)
        hidden == Concat([n \in 1..Len(hides) |->
                              Subtree(old, hides[n], kind, FALSE, FALSE)])
        below == Concat([n \in 1..Len(node.kids) |->
                            Cleanups(old, new, node.kids[n], kind, dom,
                                     [here |-> node.kids[n] \in placed, placing |-> placed])])
        inserting == IF steps /\ place.here THEN <<DomOp("place", path, place.placing)>>
                     ELSE <<>>
        updating == IF steps /\ known /\ IsDomNode(node) THEN <<DomOp("update", path, {})>>
                    ELSE <<>>
        \* Each component's insertion effects, cleanups then setups, come
        \* just before its layout cleanups.
        inserted == IF kind # "layout" THEN <<>>
                    ELSE FxOps(path, node, "insertion", "cleanup",
                               LAMBDA f : known /\ f.go,
                               LAMBDA f : f.old, LAMBDA f : f.oldDeps)
                         \o FxOps(path, node, "insertion", "setup", LAMBDA f : f.go,
                                  LAMBDA f : f.ctx, LAMBDA f : f.deps)
        \* A reattached layout effect was cleaned up when it was hidden.
        mine == IF node.hidden THEN <<>>
                ELSE FxOps(path, node, kind, "cleanup",
                           \* componentWillUnmount does not run for an update.
                           LAMBDA f : /\ known /\ f.go /\ f.tag \notin {"class", "catch", "callback"}
                                      /\ ~node.back
                                      /\ ~(node.reattach /\ kind = "layout"),
                           LAMBDA f : f.old, LAMBDA f : f.oldDeps)
    IN deleted \o hidden \o below \o inserting \o inserted \o mine \o updating

\* The effect events that take the closure of this render, before anything
\* else in the commit.
RECURSIVE Events(_, _)
Events(new, path) ==
    LET node == new[path]
    IN FxOps(path, node, "event", "setup", LAMBDA f : f.go,
             LAMBDA f : f.ctx, LAMBDA f : f.deps)
       \o Concat([n \in 1..Len(node.kids) |-> Events(new, node.kids[n])])

RECURSIVE Setups(_, _, _)
Setups(new, path, kind) ==
    LET node == new[path]
        below == Concat([n \in 1..Len(node.kids) |-> Setups(new, node.kids[n], kind)])
        all == node.back \/ (node.reattach /\ kind = "layout")
        mine == IF node.hidden THEN <<>>
                ELSE FxOps(path, node, kind, "setup", LAMBDA f : all \/ f.go,
                           LAMBDA f : f.ctx,
                           \* A class shown again mounts: it does not update.
                           LAMBDA f : IF f.tag = "class" /\ all THEN <<>> ELSE f.deps)
    IN below \o mine

(* StrictMode mounts, unmounts and mounts again the effects of every new   *)
(* instance, and in React 19 also of one that Suspense shows again.        *)
(* React 18 unmounts them children first, React 19 parent first. React 19 *)
(* also leaves alone the fallback of a boundary whose parent was there     *)
(* already (held), even when the boundary itself is new.                   *)
(* React 18 replays everything new at once, React 19 one new subtree, or   *)
(* one boundary's shown content, after the other. What an Activity shows   *)
(* again is replayed as one.                                               *)
RECURSIVE Replayed(_, _, _, _, _)
Replayed(old, new, path, parentFirst, held) ==
    LET node == new[path]
        known == path \in DOMAIN old /\ old[path].gen = node.gen
        replay == /\ ~node.hidden
                  /\ ~known \/ (ReactMajor >= 19 /\ old[path].hidden)
        skipped(c) == /\ ReactMajor >= 19 /\ held
                      /\ \E m \in DOMAIN node.fallback : node.fallback[m] = c
        below == Concat([n \in 1..Len(node.kids) |->
                            IF skipped(node.kids[n]) THEN <<>>
                            ELSE Replayed(old, new, node.kids[n], parentFirst, known)])
        mine == IF replay THEN <<path>> ELSE <<>>
    IN IF parentFirst THEN mine \o below ELSE below \o mine

BelowPath(path, p) == Len(p) > Len(path) /\ SubSeq(p, 1, Len(path)) = path

\* What React 19 replays one at a time, each as the paths it starts from.
\* A boundary's content, and its fallback, each come as one.
RECURSIVE Groups(_, _, _, _)
Groups(old, new, path, recovered) ==
    IF path \notin DOMAIN old \/ old[path].gen # new[path].gen THEN << <<path>> >>
    ELSE LET node == new[path]
             placed(c) == c \notin DOMAIN old \/ old[c].gen # new[c].gen
             again(c) == ~placed(c) /\ old[c].hidden /\ ~new[c].hidden
             below(cs) == Concat([n \in 1..Len(cs) |-> Groups(old, new, cs[n], recovered)])
             together(cs) ==
                 LET mine == SelectSeq(cs, LAMBDA c : placed(c) \/ again(c))
                 IN (IF mine = <<>> THEN <<>> ELSE <<mine>>)
                    \o below(SelectSeq(cs, LAMBDA c : ~placed(c) /\ ~again(c)))
             \* React 19 looks for what was shown again, below an Activity or
             \* the content of a boundary that stays as it was, only if
             \* something there is new.
             news == \E c \in DOMAIN new : placed(c) /\ BelowPath(path, c)
         IN IF node.type = "$activity" THEN
                IF old[path].el.props.mode = "hidden" /\ node.el.props.mode = "visible"
                THEN together(node.kids)
                ELSE IF news THEN below(node.kids) ELSE <<>>
            ELSE IF node.type # "$suspense" THEN below(node.kids)
            ELSE IF path \in recovered THEN <<>>
            \* A boundary that was there does not have a new fallback replayed.
            ELSE (IF old[path].showing \in {"fallback", "dehydrated"} /\ node.showing = "content"
                  THEN together(node.content)
                  ELSE IF news THEN below(node.content) ELSE <<>>)
                 \o below(SelectSeq(node.fallback, LAMBDA c : ~placed(c)))

StrictOps(old, new, recovered) ==
    LET Ops(paths, kind, run) ==
            Concat([n \in 1..Len(paths) |->
                FxOps(paths[n], new[paths[n]], kind, run,
                      \* React 18 does not replay ref callbacks, nor a class
                      \* without componentDidMount. Neither version replays
                      \* componentDidCatch.
                      LAMBDA f :
                          /\ f.tag \notin {"catch", "callback"}
                          /\ ReactMajor >= 19 \/ ~IsRef(f)
                          /\ ReactMajor >= 19 \/ f.tag # "class"
                             \/ "componentDidMount" \in
                                   InitState(new[paths[n]].type,
                                             new[paths[n]].el.props)["$class"],
                      LAMBDA f : f.ctx,
                      LAMBDA f : IF f.tag = "class" THEN <<>> ELSE f.deps)])
        Replay(roots) ==
            LET Under(parentFirst) ==
                    Concat([n \in 1..Len(roots) |->
                        Replayed(old, new, roots[n], parentFirst, roots[n] # RootPath)])
                down == Under(ReactMajor >= 19)
                up == Under(FALSE)
            IN Ops(down, "layout", "cleanup") \o Ops(down, "passive", "cleanup")
               \o Ops(up, "layout", "setup") \o Ops(up, "passive", "setup")
        groups == IF ReactMajor = 18 THEN << <<RootPath>> >> ELSE Groups(old, new, RootPath, recovered)
    IN Concat([n \in 1..Len(groups) |-> Replay(groups[n])])

----------------------------------------------------------------------------
(* The DOM while a commit changes it: a tree like the committed one, from *)
(* the old to the new, one step at a time.                               *)
Without(s, path) == SelectSeq(s, LAMBDA c : c # path)

RECURSIVE Whole(_, _)
Whole(tree, path) ==
    FoldSeq(LAMBDA a, c : a @@ Whole(tree, c), (path :> tree[path]), tree[path].kids)

DomStep(dom, tree, op) ==
    LET path == op.path
        parent == SubSeq(path, 1, Len(path) - 1)
    IN CASE op.how = "remove" ->
              IF parent \in DOMAIN dom
              THEN [dom EXCEPT ![parent].kids = Without(@, path)]
              ELSE EmptyFn
         \* Its attributes, its text and whether it shows: its kids move by
         \* their own steps.
         [] op.how = "update" ->
              Put(dom, path, [tree[path] EXCEPT !.kids = dom[path].kids])
         [] op.how = "place" ->
              LET all == Whole(tree, path) @@ dom
              IN IF parent \notin DOMAIN tree THEN all
                 ELSE LET kids == Without(dom[parent].kids, path)
                          order == tree[parent].kids
                          mine == CHOOSE n \in DOMAIN order : order[n] = path
                          \* before the first later sibling that stays put
                          next == {n \in DOMAIN order :
                                      /\ n > mine /\ order[n] \notin op.placing
                                      /\ \E m \in DOMAIN kids : kids[m] = order[n]}
                          at == IF next = {} THEN Len(kids) + 1
                                ELSE LET first == CHOOSE n \in next : \A m \in next : n <= m
                                     IN CHOOSE m \in DOMAIN kids : kids[m] = order[first]
                      IN [all EXCEPT ![parent].kids =
                              SubSeq(kids, 1, at - 1) \o <<path>>
                              \o SubSeq(kids, at, Len(kids))]

----------------------------------------------------------------------------
(* Running effects and handlers *)

Alive(t, self) == self.path \in DOMAIN t /\ t[self.path].gen = self.gen

(* React drops an update that changes nothing when the instance has        *)
(* nothing else pending; otherwise it queues it and finds out in render.   *)
(* A dropped one asks for no render, but stays in React's queue until the  *)
(* component is next called. It changes no state then, so only its lane is *)
(* kept, in stale.                                                         *)
Enqueue(t, u, lane, world) ==
    IF ~Alive(t, u.to) THEN t
    ELSE IF "callback" \in DOMAIN u
            /\ ~Assert(t[u.to.path].type # "$form" /\ IsClass(t[u.to.path].type, t[u.to.path].el.props),
                       "WithCallback is for a class component: useState has no callback")
    THEN t
    ELSE IF u.fn = "$optimistic"
            /\ Assert(ReactMajor >= 19,
                      "AddOptimistic needs ReactMajor = 19: React 18 has no useOptimistic")
    THEN [t EXCEPT ![u.to.path].q = Append(@,
            [to |-> u.to, hook |-> u.hook, fn |-> u.fn, arg |-> u.arg, trans |-> FALSE,
             lane |-> "sync"])]
    ELSE LET node == t[u.to.path]
             l == IF u.trans THEN "transition" ELSE lane
             base == [to |-> u.to, hook |-> u.hook, fn |-> u.fn, arg |-> u.arg,
                      trans |-> u.trans, lane |-> l]
             raw0 == IF "readsWorld" \in DOMAIN u THEN Put(base, "readsWorld", TRUE) ELSE base
             raw == IF "callback" \in DOMAIN u THEN Put(raw0, "callback", u.callback) ELSE raw0
             canEager == u.eager /\ (node.type = "$form" \/ ~IsClass(node.type, node.el.props))
                         /\ node.q = <<>> /\ ~node.alt
             eagerState == IF canEager THEN Queue!ApplyUpdateWith(node.state, raw, world)
                           ELSE node.state
             eager == canEager /\ eagerState = node.state
             \* React computes eagerState at dispatch on an empty queue and reuses
             \* it at render (hasEagerState): keep a WithWorld(Update)'s value as a set.
             queued == IF canEager /\ "readsWorld" \in DOMAIN u /\ u.fn # "set"
                       THEN [base EXCEPT !.fn = "set", !.arg = eagerState[u.hook]]
                       ELSE raw
             \* A Set overwrites an earlier Set to the same hook in the same
             \* lane when no later update touches that hook, keeping pending
             \* queues finite when an event fires again before a transition renders.
             same == IF queued.fn # "set" \/ "callback" \in DOMAIN queued THEN {}
                     ELSE {i \in DOMAIN node.q :
                              /\ node.q[i].hook = queued.hook
                              /\ node.q[i].fn = "set"
                              /\ node.q[i].lane = queued.lane
                              /\ node.q[i].trans = queued.trans
                              /\ "callback" \notin DOMAIN node.q[i]
                              /\ \A j \in (i + 1)..Len(node.q) : node.q[j].hook # queued.hook}
         IN IF eager
            THEN IF node.type = "$form" THEN t
                 ELSE [t EXCEPT ![u.to.path].stale = @ \cup {l}]
            ELSE IF same # {}
            THEN [t EXCEPT ![u.to.path].q[CHOOSE i \in same : TRUE] = queued]
            ELSE [t EXCEPT ![u.to.path].q = Append(@, queued)]

EnqueueAll(t, updates, lane, world) ==
    FoldSeq(LAMBDA a, u : Enqueue(a, u, lane, world), t, updates)

Tasks(ctx, type, started) ==
    [n \in 1..Len(started) |-> [type |-> type, ctx |-> ctx] @@ started[n]]

RefsOf(refs, self) == IF self \in DOMAIN refs THEN refs[self] ELSE EmptyFn

WriteRef(refs, u) == Put(refs, u.to, Put(RefsOf(refs, u.to), u.hook, u.arg))

\* this.props, this.state and (if used) this.context of a class node.
ThisOf(node) ==
    LET base == [props |-> node.el.props, state |-> node.state]
    IN IF "$context" \in DOMAIN node.deps
       THEN Put(base, "context", node.deps["$context"])
       ELSE base

\* Save the last committed `this` of each class instance being removed, so a
\* ref callback detach or late task still reads the final props/state/context.
RECURSIVE SaveClasses(_, _, _)
SaveClasses(rs, old, paths) ==
    IF paths = {} THEN rs
    ELSE LET p == CHOOSE x \in paths : TRUE
             node == old[p]
             next == IF /\ node.type \notin {"$host", "$text", "$provider", "$suspense",
                                             "$form", "$activity", "$portal"}
                        /\ IsClass(node.type, node.el.props)
                     THEN WriteRef(rs, [to |-> [path |-> p, gen |-> node.gen],
                                        hook |-> "$this", arg |-> ThisOf(node)])
                     ELSE rs
         IN SaveClasses(next, old, paths \ {p})

KeepClasses(rs, old, new) ==
    SaveClasses(rs, old, {p \in DOMAIN old : ~Survives(old, new, p)})

(* useActionState. What runs and waits is kept with the instance's refs.    *)
(* b is [s, updates, tasks]: the state, and what the dispatches add.        *)
Queued(hook) == hook \o " actions"

Busy(refs, self, hook) ==
    Queued(hook) \in DOMAIN RefsOf(refs, self) /\ RefsOf(refs, self)[Queued(hook)].running

ActionTask(hook, pending, previous, arg) ==
    [name |-> hook, arg |-> <<previous, arg>>, action |-> TRUE, pending |-> pending]

Keep(s, self, hook, entry) ==
    [s EXCEPT !.refs = WriteRef(@, [to |-> self, hook |-> Queued(hook), arg |-> entry])]

StartAction(b, u) ==
    IF ~Assert(ReactMajor >= 19,
               "DispatchAction needs ReactMajor = 19: React 18 has no useActionState")
       \/ ~Alive(b.s.tree, u.to) THEN b
    ELSE LET mine == RefsOf(b.s.refs, u.to)
             there == Queued(u.hook) \in DOMAIN mine
             last == IF there THEN mine[Queued(u.hook)].last
                     ELSE b.s.tree[u.to.path].state[u.hook]
         IN IF Busy(b.s.refs, u.to, u.hook)
            THEN [b EXCEPT !.s = Keep(@, u.to, u.hook,
                    [mine[Queued(u.hook)] EXCEPT !.waiting = Append(@, u.arg[2])]),
                  \* React 19 queues isPending optimistically, which never bails out.
                  !.updates = Append(@, [Set(u.to, u.arg[1], TRUE) EXCEPT !.eager = FALSE])]
            ELSE [s |-> Keep(b.s, u.to, u.hook,
                            [running |-> TRUE, last |-> last, waiting |-> <<>>]),
                  updates |-> Append(b.updates, Set(u.to, u.arg[1], TRUE)),
                  tasks |-> Append(b.tasks,
                                   ActionTask(u.hook, u.arg[1], last, u.arg[2]))]

\* An action of useActionState returned: its Set is the next state.
FinishAction(s, task, result) ==
    LET self == task.ctx.self
        hook == task.name
        mine == SelectSeq(result.updates, LAMBDA u : u.hook = hook /\ u.fn = "set")
        next == IF mine = <<>> THEN task.arg[1] ELSE mine[Len(mine)].arg
        others == SelectSeq(result.updates, LAMBDA u : u.hook # hook \/ u.fn # "set")
        entry == RefsOf(s.refs, self)[Queued(hook)]
    IN IF entry.waiting # <<>>
       THEN [s |-> Keep(s, self, hook,
                        [running |-> TRUE, last |-> next, waiting |-> Tail(entry.waiting)]),
             result |-> [result EXCEPT !.updates = others,
                 !.tasks = Append(@, ActionTask(hook, task.pending, next, Head(entry.waiting)))]]
       ELSE [s |-> Keep(s, self, hook,
                        [running |-> FALSE, last |-> next, waiting |-> <<>>]),
             result |-> [result EXCEPT !.updates = others \o
                 <<Transition(Set(self, hook, next)),
                   Transition(Set(self, task.pending, FALSE))>>]]

(* The instances whose external store now gives another snapshot than the  *)
(* one they rendered get an urgent render.                                 *)
\* The stores of an instance for which that is so.
SnapshotArg(h, self, props, refs, inRender) ==
    IF "refs" \in DOMAIN h
    THEN [self |-> self, props |-> props,
          refs |-> RefsOf(refs, self), inRender |-> inRender]
    ELSE IF "perInstance" \in DOMAIN h
    THEN [self |-> self, props |-> props]
    ELSE props

Moved(path, node, world, refs) ==
    IF \/ node.type \in {"$suspense", "$host", "$provider", "$text", "$portal", "$form",
                         "$activity"}
       \/ node.off
    THEN {}
    ELSE LET init == InitState(node.type, node.el.props)
             hooks == IF "$hooks" \in DOMAIN init THEN init["$hooks"] ELSE <<>>
             self == [path |-> path, gen |-> node.gen]
         IN {hooks[i].name : i \in
                {j \in DOMAIN hooks :
                    /\ hooks[j].kind = "store"
                    /\ Apply(hooks[j].name, world,
                             SnapshotArg(hooks[j], self, node.el.props, refs, FALSE))
                       # node.state[hooks[j].name]}}

\* What React reads before a transition commits, subscribed or not.
Stale(path, node, world, refs) == Moved(path, node, world, refs) # {}

(* A store tells its listeners. With a StoreSubscription the instance is   *)
(* one only between the setup and the cleanup.                             *)
Heard(node, name) ==
    \/ name \in node.subs
    \/ ~\E n \in DOMAIN node.fx : node.fx[n].tag = "subscribe" /\ node.fx[n].id = name

Force(self) ==
    [to |-> self, hook |-> "$store", fn |-> "$force", arg |-> 0, trans |-> FALSE,
     lane |-> "sync"]

\* One is queued already. A whole update is not compared with it: TLC cannot
\* compare the arg of a user's update, which may be of any kind, with 0.
Forced(q) == \E n \in DOMAIN q : q[n].hook = "$store" /\ q[n].lane = "sync"

Notify(t, world, refs) ==
    [p \in DOMAIN t |->
        LET f == Force([path |-> p, gen |-> t[p].gen])
        IN IF (\E name \in Moved(p, t[p], world, refs) : Heard(t[p], name)) /\ ~Forced(t[p].q)
           THEN [t[p] EXCEPT !.q = Append(@, f)]
           ELSE t[p]]

\* Do, with the instance's refs and DOM node as they are now.
Call(s, type, action, ctx) ==
    LET \* The methods of a class (lifecycles, handlers, tasks, ref callbacks)
        \* read `this`, not the render they come from — including after unmount.
        mine == RefsOf(s.refs, ctx.self)
        live == IF Alive(s.tree, ctx.self) /\ IsClass(type, ctx.props)
                THEN <<ThisOf(s.tree[ctx.self.path])>>
                ELSE IF "$this" \in DOMAIN mine THEN <<mine["$this"]>>
                ELSE <<>>
        now == IF live = <<>> THEN ctx
               ELSE LET base == [ctx EXCEPT !.props = live[1].props,
                                            !.state = live[1].state]
                    IN IF "context" \in DOMAIN live[1]
                       THEN Put(base, "context", live[1].context)
                       ELSE base
        dom == IF "dom" \in DOMAIN ctx THEN ctx.dom
               ELSE IF Alive(s.tree, ctx.self) THEN FirstDom(s.tree, ctx.self.path)
               ELSE NoInstance
    IN Do(type, action,
          now @@ [refs |-> mine, dom |-> dom,
                  committed |-> IF "page" \in DOMAIN s THEN s.page ELSE s.tree],
          s.world)

RECURSIVE Absorb(_, _, _, _, _)
RECURSIVE Called(_, _, _, _, _)
RECURSIVE Invoked(_, _, _)
RECURSIVE Emitted(_, _, _)

\* arg is compared last: only tasks of one name need args that TLC can compare.
Cancelled(t, cancel) ==
    \E c \in cancel : /\ c.name = t.name /\ c.action = t.action
                      /\ c.pending = t.pending /\ c.arg = t.arg

CancelledByName(t, result) ==
    "cancelNames" \in DOMAIN result /\ ~t.action /\ t.name \in result.cancelNames

\* Cancelling a Shared task silences only this caller's continuation so the
\* promise still settles for other Awaiters (as a JS ignore flag does).
\* For a Shared(Timer), Cancel / CancelNamed is clearTimeout: the timer is
\* dropped so it never fires and other Awaiters stay pending.
CancelTasks(ts, self, result) ==
    IF result.cancel = {} /\ "cancelNames" \notin DOMAIN result THEN ts
    ELSE LET Hit(t) == ~IsMessage(t) /\ t.ctx.self = self
                       /\ (\/ Cancelled(t, result.cancel)
                           \/ CancelledByName(t, result))
             kept == SelectSeq(ts, LAMBDA t : ~(Hit(t) /\ (~IsShared(t) \/ IsTimer(t))))
         IN [i \in DOMAIN kept |->
                IF Hit(kept[i]) THEN Put(kept[i], "silent", TRUE) ELSE kept[i]]

\* What a Result does to the state s = [tree, world, tasks, refs, eventListeners, log, settled].
\* A ref outlives its instance: a late task can still read it. Dispatches to
\* useActionState only add refs, updates and tasks.
ResolveOne(st, u) ==
    IF u.name \in DOMAIN st /\ u.arg \in DOMAIN st[u.name] THEN st
    ELSE Put(st, u.name, Put(IF u.name \in DOMAIN st THEN st[u.name] ELSE EmptyFn,
                             u.arg, [done |-> TRUE]))

Absorb(s, result, type, ctx, lane) ==
    IF /\ Flushes(result)
       /\ ~Assert(FALSE, "FlushSync is for a handler or a task. In an effect or a lifecycle method React warns and does not flush; in an Env result, a listener of an event, a form action, useActionState or a method of a handle it is not modelled")
    THEN s ELSE
    LET dispatched == SelectSeq(result.updates, LAMBDA u : u.fn = "$action")
        d == FoldSeq(StartAction, [s |-> s, updates |-> <<>>, tasks |-> <<>>], dispatched)
        calls == SelectSeq(result.updates,
                           LAMBDA u : u.fn \in {"$invoke", "$listen", "$unlisten", "$emit", "$world"})
        plain == SelectSeq(result.updates,
                           LAMBDA u : u.fn \notin {"$ref", "$action", "$invoke",
                                                   "$listen", "$unlisten", "$emit",
                                                   "$world", "$resolve"})
        queued == EnqueueAll(s.tree,
                      IF dispatched = <<>> THEN plain ELSE plain \o d.updates, lane, result.world)
        nextRefs == FoldSeq(WriteRef, IF dispatched = <<>> THEN s.refs ELSE d.s.refs,
                            SelectSeq(result.updates, LAMBDA u : u.fn = "$ref"))
        next == [s EXCEPT
            !.world = result.world,
            !.tree = IF result.world = s.world THEN queued
                     ELSE Notify(queued, result.world, nextRefs),
            !.refs = nextRefs,
            !.settled = FoldSeq(ResolveOne, @,
                                SelectSeq(result.updates, LAMBDA u : u.fn = "$resolve")),
            !.tasks = CancelTasks(@, ctx.self, result)
                      \o Tasks(ctx, type, IF dispatched = <<>> THEN result.tasks
                                           ELSE result.tasks \o d.tasks)]
    IN IF calls = <<>> THEN next
       ELSE FoldSeq(LAMBDA a, u : Called(a, u, type, ctx, lane), next, calls)

\* The updates that call something, or change who is called, in their order.
Called(s, u, type, ctx, lane) ==
    CASE u.fn = "$invoke" -> Invoked(s, u, lane)
      [] u.fn = "$listen" ->
           [s EXCEPT !.eventListeners = Append(@,
               (IF "node" \in DOMAIN u THEN ("node" :> u.node) ELSE EmptyFn)
               @@ (IF "arg" \in DOMAIN u THEN ("arg" :> u.arg) ELSE EmptyFn)
               @@ [name |-> u.name, type |-> type, ctx |-> ctx])]
      \* The one that this closure added, or else the oldest of the instance.
      [] u.fn = "$unlisten" ->
           LET SameNode(l) == IF "node" \in DOMAIN u
                              THEN "node" \in DOMAIN l /\ l.node = u.node
                              ELSE "node" \notin DOMAIN l
               SameArg(l) == IF "arg" \in DOMAIN u
                             THEN "arg" \in DOMAIN l /\ l.arg = u.arg
                             ELSE "arg" \notin DOMAIN l
               mine == {n \in DOMAIN s.eventListeners :
                           /\ s.eventListeners[n].name = u.name
                           /\ s.eventListeners[n].ctx.self = u.to
                           /\ SameNode(s.eventListeners[n])
                           /\ SameArg(s.eventListeners[n])}
               same == {n \in mine : s.eventListeners[n].ctx = ctx}
               among == IF same # {} THEN same ELSE mine
               first == CHOOSE n \in among : \A m \in among : n <= m
           IN IF mine = {} THEN s
              ELSE [s EXCEPT !.eventListeners =
                        SubSeq(@, 1, first - 1) \o SubSeq(@, first + 1, Len(@))]
      [] u.fn = "$emit" -> Emitted(s, u, lane)
      [] u.fn = "$world" ->
           LET w == u.patch @@ s.world
           IN [s EXCEPT !.world = w,
                        !.tree = IF w = s.world THEN @ ELSE Notify(@, w, s.refs)]

(* Every listener there is when the event is dispatched, unless one before *)
(* it removed it. Updates have the priority of the code that dispatches it; *)
(* an event that a listener of an event of the world dispatches has its    *)
(* own, the default one.                                                   *)
Emitted(s, u, lane) ==
    LET SameNode(l) == IF "node" \in DOMAIN u
                       THEN "node" \in DOMAIN l /\ l.node = u.node
                       ELSE "node" \notin DOMAIN l
        mine == SelectSeq(s.eventListeners,
                          LAMBDA l : l.name = u.name /\ SameNode(l))
        now == IF u.from = "listener" THEN "default" ELSE lane
        Inner(updates) ==
            [n \in DOMAIN updates |->
                IF updates[n].fn = "$emit" /\ u.from # "react"
                THEN [updates[n] EXCEPT !.from = "listener"] ELSE updates[n]]
        \* Cheap comparisons first: states of two components do not compare.
        There(a, l) ==
            \E n \in DOMAIN a.eventListeners :
                LET m == a.eventListeners[n]
                IN m.name = l.name /\ m.type = l.type /\ m.ctx.self = l.ctx.self
                   /\ ("node" \in DOMAIN m <=> "node" \in DOMAIN l)
                   /\ ("node" \in DOMAIN l => m.node = l.node)
                   /\ ("arg" \in DOMAIN m <=> "arg" \in DOMAIN l)
                   /\ ("arg" \in DOMAIN l => m.arg = l.arg)
                   /\ m.ctx = l.ctx
        Deliver(a, l) ==
            IF ~There(a, l) THEN a ELSE
            LET action == IF "arg" \in DOMAIN l THEN <<"event", u.name, l.arg>>
                          ELSE <<"event", u.name>>
                result == Call(a, l.type, action, l.ctx)
            IN Absorb(a, [result EXCEPT !.updates = Inner(@)], l.type, l.ctx, now)
    IN FoldSeq(Deliver, s, mine)

\* A method of an imperative handle, run by the child that made it.
Invoked(s, u, lane) ==
    IF u.handle = NoHandle THEN s
    ELSE IF ~Alive(s.tree, u.handle.to) THEN s
    ELSE LET type == s.tree[u.handle.to.path].type
         IN Absorb(s, Call(s, type, <<"method", u.handle.id, u.method, u.arg>>,
                           u.handle.ctx),
                   type, u.handle.ctx, lane)

Phase(op) ==
    CASE IsRef(op) /\ op.run = "setup" -> "R+"
      [] IsRef(op) /\ op.run = "cleanup" -> "R-"
      [] ~IsRef(op) /\ op.kind = "layout" /\ op.run = "setup" -> "L+"
      [] ~IsRef(op) /\ op.kind = "layout" /\ op.run = "cleanup" -> "L-"
      [] op.kind = "insertion" /\ op.run = "setup" -> "I+"
      [] op.kind = "insertion" /\ op.run = "cleanup" -> "I-"
      [] op.kind = "passive" /\ op.run = "setup" -> "P+"
      [] op.kind = "passive" /\ op.run = "cleanup" -> "P-"

\* The lifecycle method an operation on a class stands for, if it has it.
RunClass(s, op, lane) ==
    LET method == IF op.tag = "catch" THEN "componentDidCatch"
                  ELSE IF op.run = "cleanup" THEN "componentWillUnmount"
                  ELSE IF op.deps = <<>> THEN "componentDidMount"
                  ELSE "componentDidUpdate"
        action == IF method = "componentDidUpdate" THEN <<method>> \o op.deps
                  ELSE <<method>>
        entry == [e |-> method, c |-> op.type, k |-> op.key, id |-> "", d |-> <<>>]
        callCtx == IF "dom" \in DOMAIN op THEN op.ctx @@ [dom |-> op.dom] ELSE op.ctx
    IN IF method \notin InitState(op.type, op.ctx.props)["$class"] THEN s
       ELSE Absorb([s EXCEPT !.log = Trail(@, entry)],
                   Call(s, op.type, action, callCtx), op.type, op.ctx, lane)

RunCallback(s, op, lane) ==
    LET entry == [e |-> "setStateCallback", c |-> op.type, k |-> op.key,
                  id |-> op.id, d |-> <<>>]
    IN Absorb([s EXCEPT !.log = Trail(@, entry)],
              Call(s, op.type, <<"setStateCallback", op.id>>, op.ctx),
              op.type, op.ctx, lane)

\* The handle of useImperativeHandle: setting it up writes the ref that was
\* the last dependency, and cleaning it up empties it.
RunHandle(s, op) ==
    LET ref == op.deps[Len(op.deps)]
        handle == IF op.run = "cleanup" THEN NoHandle
                  ELSE [to |-> op.ctx.self, id |-> op.id, ctx |-> op.ctx]
        entry == [e |-> "H+", c |-> op.type, k |-> op.key, id |-> op.id,
                  d |-> SubSeq(op.deps, 1, Len(op.deps) - 1)]
    IN IF ref = NoRef THEN s
       ELSE [s EXCEPT !.refs = WriteRef(@, [to |-> ref.self, hook |-> ref.name,
                                             arg |-> handle]),
                      !.log = IF op.run = "setup" THEN Trail(@, entry) ELSE @]

\* A StoreSubscription: the instance listens from its setup to its cleanup.
RunSubscription(s, op, lane) ==
    LET self == op.ctx.self
        setup == op.run = "setup"
        entry == [e |-> Phase(op), c |-> op.type, k |-> op.key, id |-> op.id, d |-> op.deps]
        marked == IF ~Alive(s.tree, self) THEN s.tree
                  ELSE [s.tree EXCEPT ![self.path].subs =
                            IF setup THEN @ \cup {op.id} ELSE @ \ {op.id}]
        before == [s EXCEPT !.tree = marked, !.log = Trail(@, entry)]
        after == Absorb(before, Call(before, op.type, <<op.run, op.id>>, op.ctx),
                        op.type, op.ctx, lane)
    \* React reads the snapshot again: it may have changed since the render.
    IN IF setup THEN [after EXCEPT !.tree = Notify(@, after.world, after.refs)] ELSE after

RunOp(s, op, lane) ==
    IF op.run = "dom" THEN [s EXCEPT !.page = DomStep(@, s.tree, op)]
    ELSE IF op.run = "renders" THEN [s EXCEPT !.log = @ \o op.log]
    ELSE IF op.run = "recoverable"
    THEN Absorb([s EXCEPT !.log = Trail(@, [e |-> "recoverable", c |-> "", k |-> ""])],
                Call(s, op.type, <<"recoverableError">>, op.ctx),
                op.type, op.ctx, lane)
    ELSE IF op.kind = "event"
    THEN IF Assert(ReactMajor >= 19,
                   "UseEffectEvent needs ReactMajor = 19: React 18 has no useEffectEvent")
         THEN [s EXCEPT !.refs = WriteRef(@, [to |-> op.ctx.self, hook |-> "$event",
                                               arg |-> op.ctx])]
         ELSE s
    ELSE IF op.tag = "handle" THEN RunHandle(s, op)
    ELSE IF op.tag = "subscribe" THEN RunSubscription(s, op, lane)
    ELSE IF op.tag \in {"class", "catch"} THEN RunClass(s, op, lane)
    ELSE IF op.tag = "callback" THEN RunCallback(s, op, lane)
    \* React checks the snapshot again when it subscribes: after hydration it
    \* may differ from the server's.
    ELSE IF op.tag = "store" /\ op.run = "setup"
    THEN [s EXCEPT !.tree = Notify(@, s.world, s.refs),
                   !.log = Trail(@, [e |-> Phase(op), c |-> op.type, k |-> op.key,
                                     id |-> op.id, d |-> op.deps])]
    ELSE LET callCtx == IF IsRef(op)
                        THEN op.ctx @@ [dom |-> IF op.run = "setup" /\ op.path \in DOMAIN s.tree
                                                THEN [path |-> op.path, gen |-> s.tree[op.path].gen]
                                                ELSE NoInstance]
                        ELSE IF "dom" \in DOMAIN op
                        THEN op.ctx @@ [dom |-> op.dom]
                        ELSE op.ctx
             result == IF op.tag = "store" THEN Nothing(s.world)
                       ELSE Call(s, op.type, <<op.run, op.id>>, callCtx)
             entry == [e |-> Phase(op), c |-> op.type, k |-> op.key, id |-> op.id,
                       d |-> op.deps]
         IN IF /\ op.kind = "insertion"
               /\ ~Assert(\A n \in DOMAIN result.updates :
                             result.updates[n].fn \in {"$ref", "$listen", "$unlisten"},
                         "An insertion effect must not update state: React warns. It can only SetRef")
            THEN s
            ELSE Absorb([s EXCEPT !.log = Trail(@, entry)], result, op.type, op.ctx, lane)

RunOps(s, ops, lane) == FoldSeq(LAMBDA a, op : RunOp(a, op, lane), s, ops)

\* Forget what only this commit needed, so equal trees are equal states.
Settle(t) ==
    [p \in DOMAIN t |->
        [t[p] EXCEPT !.reattach = FALSE, !.fresh = FALSE, !.back = FALSE,
            !.fx = [n \in DOMAIN SelectSeq(t[p].fx, LAMBDA x : x.tag \notin {"catch", "callback"}) |->
                       LET f == SelectSeq(t[p].fx, LAMBDA x : x.tag \notin {"catch", "callback"})[n]
                           \* componentDidUpdate's arguments are used up.
                           deps == IF f.tag = "class" THEN <<>> ELSE f.deps
                       IN [f EXCEPT !.go = FALSE, !.old = f.ctx, !.deps = deps,
                                    !.oldDeps = deps]]]]
=============================================================================

---------------------------- MODULE ReactCommit -----------------------------
(***************************************************************************)
(* Internal to React: the commit phase. Which effects run, in what order,  *)
(* and what running them does.                                             *)
(***************************************************************************)
EXTENDS ReactElements, TLC

CONSTANTS ReactMajor, Trace, Do(_, _, _, _), Apply(_, _, _)

Queue == INSTANCE ReactQueue

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

RECURSIVE FoldSeq(_, _, _)
FoldSeq(Op(_, _), acc, s) ==
    IF s = <<>> THEN acc ELSE FoldSeq(Op, Op(acc, Head(s)), Tail(s))

RECURSIVE Concat(_)
Concat(ss) == IF ss = <<>> THEN <<>> ELSE Head(ss) \o Concat(Tail(ss))

Trail(s, entry) == IF Trace THEN Append(s, entry) ELSE s

Root == <<[k |-> NoKey, i |-> 1]>>

----------------------------------------------------------------------------
(* Commit: from the committed tree and the rendered one, the effects to    *)
(* run, as operations. One kind of effect runs all its cleanups, then all  *)
(* its setups.                                                             *)

Survives(old, new, p) == p \in DOMAIN new /\ new[p].gen = old[p].gen

Op(run, path, node, fx, ctx, deps) ==
    [run |-> run, kind |-> fx.kind, id |-> fx.id, deps |-> deps, ctx |-> ctx,
     type |-> node.type, key |-> node.key, path |-> path]

FxOps(path, node, kind, run, Keep(_), Ctx(_), Deps(_)) ==
    LET mine == SelectSeq(node.fx, LAMBDA f : f.kind = kind /\ Keep(f))
    IN [n \in 1..Len(mine) |-> Op(run, path, node, mine[n], Ctx(mine[n]), Deps(mine[n]))]

\* Every effect of a subtree that goes away, or that is hidden: parent first.
RECURSIVE Drop(_, _, _)
Drop(old, path, kind) ==
    LET node == old[path]
        mine == IF node.hidden /\ kind = "layout" THEN <<>>
                ELSE FxOps(path, node, kind, "cleanup", LAMBDA f : TRUE,
                           LAMBDA f : f.ctx, LAMBDA f : f.deps)
    IN mine \o Concat([n \in 1..Len(node.kids) |-> Drop(old, node.kids[n], kind)])

RECURSIVE Cleanups(_, _, _, _)
Cleanups(old, new, path, kind) ==
    LET node == new[path]
        known == path \in DOMAIN old /\ old[path].gen = node.gen
        gone == IF ~known THEN <<>>
                ELSE SelectSeq(old[path].kids, LAMBDA c : ~Survives(old, new, c))
        deleted == Concat([n \in 1..Len(gone) |-> Drop(old, gone[n], kind)])
        below == Concat([n \in 1..Len(node.kids) |->
                            Cleanups(old, new, node.kids[n], kind)])
        hides == node.hidden /\ known /\ ~old[path].hidden /\ kind = "layout"
        mine == IF hides
                THEN FxOps(path, old[path], kind, "cleanup", LAMBDA f : TRUE,
                           LAMBDA f : f.ctx, LAMBDA f : f.deps)
                \* A reattached layout effect was cleaned up when it was hidden.
                ELSE FxOps(path, node, kind, "cleanup",
                           LAMBDA f : known /\ f.go /\ ~(node.reattach /\ kind = "layout"),
                           LAMBDA f : f.old, LAMBDA f : f.oldDeps)
    IN deleted \o below \o mine

RECURSIVE Setups(_, _, _)
Setups(new, path, kind) ==
    LET node == new[path]
        below == Concat([n \in 1..Len(node.kids) |-> Setups(new, node.kids[n], kind)])
        all == node.reattach /\ kind = "layout"
        mine == IF node.hidden THEN <<>>
                ELSE FxOps(path, node, kind, "setup", LAMBDA f : all \/ f.go,
                           LAMBDA f : f.ctx, LAMBDA f : f.deps)
    IN below \o mine

(* StrictMode mounts, unmounts and mounts again the effects of every new   *)
(* instance. React 18 unmounts them children first, React 19 parent first. *)
RECURSIVE New(_, _, _, _)
New(old, new, path, parentFirst) ==
    LET node == new[path]
        isNew == ~(path \in DOMAIN old /\ old[path].gen = node.gen) /\ ~node.hidden
        below == Concat([n \in 1..Len(node.kids) |->
                            New(old, new, node.kids[n], parentFirst)])
        mine == IF isNew THEN <<path>> ELSE <<>>
    IN IF parentFirst THEN mine \o below ELSE below \o mine

StrictOps(old, new) ==
    LET Ops(paths, kind, run) ==
            Concat([n \in 1..Len(paths) |->
                FxOps(paths[n], new[paths[n]], kind, run, LAMBDA f : TRUE,
                      LAMBDA f : f.ctx, LAMBDA f : f.deps)])
        down == New(old, new, Root, ReactMajor >= 19)
        up == New(old, new, Root, FALSE)
    IN Ops(down, "layout", "cleanup") \o Ops(down, "passive", "cleanup")
       \o Ops(up, "layout", "setup") \o Ops(up, "passive", "setup")

----------------------------------------------------------------------------
(* Running effects and handlers *)

Alive(t, self) == self.path \in DOMAIN t /\ t[self.path].gen = self.gen

(* React drops an update that changes nothing when the instance has        *)
(* nothing else pending; otherwise it queues it and finds out in render.   *)
Enqueue(t, u, lane) ==
    IF ~Alive(t, u.to) THEN t
    ELSE LET node == t[u.to.path]
             l == IF u.trans THEN "transition" ELSE lane
             queued == [to |-> u.to, hook |-> u.hook, fn |-> u.fn, arg |-> u.arg,
                        trans |-> u.trans, lane |-> l]
             eager == node.q = <<>> /\ ~node.alt
                      /\ Queue!ApplyUpdate(node.state, queued) = node.state
         IN IF eager THEN t
            ELSE [t EXCEPT ![u.to.path].q = Append(@, queued)]

EnqueueAll(t, updates, lane) ==
    FoldSeq(LAMBDA a, u : Enqueue(a, u, lane), t, updates)

Tasks(ctx, type, started) ==
    [n \in 1..Len(started) |->
        [type |-> type, name |-> started[n].name, arg |-> started[n].arg, ctx |-> ctx]]

\* What a Result does to the state s = [tree, world, tasks, log].
Absorb(s, result, type, ctx, lane) ==
    [s EXCEPT !.world = result.world,
              !.tree = EnqueueAll(@, result.updates, lane),
              !.tasks = @ \o Tasks(ctx, type, result.tasks)]

Phase(op) ==
    CASE op.kind = "layout" /\ op.run = "setup" -> "L+"
      [] op.kind = "layout" /\ op.run = "cleanup" -> "L-"
      [] op.kind = "passive" /\ op.run = "setup" -> "P+"
      [] op.kind = "passive" /\ op.run = "cleanup" -> "P-"

RunOp(s, op, lane) ==
    IF op.run = "renders" THEN [s EXCEPT !.log = @ \o op.log]
    ELSE LET result == Do(op.type, <<op.run, op.id>>, op.ctx, s.world)
             entry == [e |-> Phase(op), c |-> op.type, k |-> op.key, id |-> op.id,
                       d |-> op.deps]
         IN Absorb([s EXCEPT !.log = Trail(@, entry)], result, op.type, op.ctx, lane)

RunOps(s, ops, lane) == FoldSeq(LAMBDA a, op : RunOp(a, op, lane), s, ops)
=============================================================================

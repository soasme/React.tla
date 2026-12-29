---------------------------- MODULE ReactRender -----------------------------
(***************************************************************************)
(* Internal to React: the render phase. From the committed tree, the       *)
(* queued updates and the lanes to render, the next tree.                  *)
(***************************************************************************)
EXTENDS ReactElements, TLC

CONSTANTS ReactMajor, StrictMode, Trace,
          Render(_, _, _, _), InitState(_, _), Apply(_, _, _)

VARIABLES tree, gens, world

Queue == INSTANCE ReactQueue

EmptyFn == [x \in {} |-> 0]
Put(f, k, v) == (k :> v) @@ f

RECURSIVE FoldSeq(_, _, _)
FoldSeq(Op(_, _), acc, s) ==
    IF s = <<>> THEN acc ELSE FoldSeq(Op, Op(acc, Head(s)), Tail(s))

Trail(s, entry) == IF Trace THEN Append(s, entry) ELSE s

Root == <<[k |-> NoKey, i |-> 1]>>

----------------------------------------------------------------------------
(* A path is a sequence of segments, one per level: the key, or the        *)
(* position. Positions of fallback children are negative.                  *)
Segment(element, i) ==
    IF element.key = NoKey THEN [k |-> NoKey, i |-> i] ELSE [k |-> element.key, i |-> 0]

ChildPath(path, element, i) == Append(path, Segment(element, i))

\* The committed instance that an element at a path updates, if any.
Matches(path, element) == path \in DOMAIN tree /\ tree[path].type = element.type

NewNode(element, gen) ==
    [type |-> element.type, key |-> element.key, gen |-> gen, el |-> element,
     state |-> EmptyFn, base |-> EmptyFn, q |-> <<>>, kids |-> <<>>,
     fx |-> <<>>, events |-> {}, hidden |-> FALSE, fresh |-> TRUE,
     reattach |-> FALSE, alt |-> FALSE, showing |-> "content",
     content |-> <<>>, fallback |-> <<>>]

(* The walk carries: the new nodes, the mount counts, what was rendered,   *)
(* whether something suspended or the whole render has to be dropped, and  *)
(* what React 19 renders after the commit (prerender).                     *)
EmptyWalk == [nodes |-> EmptyFn, gens |-> gens, log |-> <<>>, pre |-> <<>>,
              susp |-> FALSE, abort |-> FALSE]

Rendered(element) == [e |-> "render", c |-> element.type, k |-> element.key]

RenderLog(acc, element) ==
    [acc EXCEPT !.log = IF StrictMode THEN Trail(Trail(@, Rendered(element)), Rendered(element))
                        ELSE Trail(@, Rendered(element))]

\* Tell each DOM element which component rendered it.
RECURSIVE Owned(_, _)
Owned(element, owner) ==
    LET all(es) == [i \in DOMAIN es |-> Owned(es[i], owner)]
        below == [element EXCEPT !.children = all(@), !.fallback = all(@)]
    IN IF element.type # "$host" THEN below
       ELSE IF Assert(ReactMajor >= 19 \/ element.props.ref.ref # "cleanup",
                      "RefCallbackWithCleanup needs ReactMajor = 19: React 18 ignores the cleanup a ref callback returns")
            THEN [below EXCEPT !.props = [ref |-> @.ref] @@ owner]
            ELSE below

\* The effects of a render: go marks those that commit has to run.
Effects(old, effects, ctx) ==
    [n \in 1..Len(effects) |->
        LET e == effects[n]
            run == old.fresh \/ e.always \/ e.deps # old.fx[n].deps
        IN [kind |-> e.kind, ref |-> e.ref, id |-> e.id, deps |-> e.deps, go |-> run,
            ctx |-> IF run THEN ctx ELSE old.fx[n].ctx,
            old |-> IF old.fresh THEN ctx ELSE old.fx[n].ctx,
            oldDeps |-> IF old.fresh THEN e.deps ELSE old.fx[n].deps]]

Quiet(fx) == [n \in DOMAIN fx |-> [fx[n] EXCEPT !.go = FALSE]]

RECURSIVE Walk(_, _, _, _, _, _)
RECURSIVE Children(_, _, _, _, _, _, _)
RECURSIVE Bail(_, _, _, _)
RECURSIVE Hide(_, _)

(* The elements of a node's children, rendered in order. With stop, as    *)
(* React 19 does under Suspense, siblings after a suspended one wait.      *)
Children(acc, path, elements, forced, lanes, sign, stop) ==
    LET Step(a, i) ==
            IF elements[i].type = "$hole" \/ (stop /\ a.susp) \/ a.abort THEN a
            ELSE Walk(a, ChildPath(path, elements[i], sign * i), elements[i],
                      forced, lanes, stop)
    IN FoldSeq(Step, acc, [i \in 1..Len(elements) |-> i])

ChildPaths(acc, path, elements, sign) ==
    SelectSeq([i \in 1..Len(elements) |->
                  IF elements[i].type = "$hole" THEN <<>>
                  ELSE ChildPath(path, elements[i], sign * i)],
              LAMBDA c : c # <<>> /\ c \in DOMAIN acc.nodes)

\* Instances that did not render: keep them, and look below for updates.
Bail(acc, path, lanes, stop) ==
    Walk(acc, path, tree[path].el, FALSE, lanes, stop)

\* A committed subtree that Suspense hides keeps its state and its queues.
Hide(acc, path) ==
    LET node == [tree[path] EXCEPT !.hidden = TRUE, !.reattach = FALSE,
                                   !.fx = Quiet(@), !.fresh = FALSE]
    IN FoldSeq(Hide, [acc EXCEPT !.nodes = Put(@, path, node)], tree[path].kids)

(* A component. forced: its parent rendered, so it was given a new element.*)
Component(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        blank == NewNode(element, gen)
        old == IF mount THEN [blank EXCEPT !.state = InitState(element.type, element.props),
                                           !.base = InitState(element.type, element.props)]
               ELSE tree[path]
        P == Queue!Process(old.base, old.q, lanes)
        reshown == ~mount /\ old.hidden
        changed == ~mount /\ P.state # old.state
        need == \/ mount \/ changed \/ element.props # old.el.props
                \/ forced /\ ~element.memo
        self == [path |-> path, gen |-> gen]
        ctx == [self |-> self, props |-> element.props, state |-> P.state]
        rendered == Render(element.type, element.props, P.state, world)
        owner == [owner |-> element.type, key |-> element.key, ctx |-> ctx]
        out == [rendered EXCEPT !.children =
                    [i \in DOMAIN @ |-> Owned(@[i], owner)]]
        node == [old EXCEPT !.el = element, !.state = P.state, !.base = P.base,
                            !.q = P.queue, !.hidden = FALSE, !.fresh = FALSE,
                            !.reattach = reshown]
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
    IN IF need THEN
           \* A render that suspends never gets to StrictMode's second call.
           IF out.suspend THEN [started EXCEPT !.log = Trail(@, Rendered(element)), !.susp = TRUE]
           ELSE LET below == Children(RenderLog(started, element), path, out.children,
                                      TRUE, lanes, 1, stop)
                    done == [node EXCEPT
                                !.fx = Effects(old, out.effects, ctx),
                                !.events = out.events,
                                !.alt = IF changed THEN TRUE ELSE @,
                                !.kids = ChildPaths(below, path, out.children, 1)]
                IN [below EXCEPT !.nodes = Put(@, path, done)]
       ELSE LET \* An update that left the state as it was: render, then stop.
                seen == IF P.processed THEN RenderLog(started, element) ELSE started
                below == FoldSeq(LAMBDA a, c : Bail(a, c, lanes, stop), seen, old.kids)
                done == [node EXCEPT
                            !.fx = Quiet(@),
                            !.alt = IF P.processed THEN FALSE ELSE @,
                            !.kids = SelectSeq(old.kids, LAMBDA c : c \in DOMAIN below.nodes)]
            IN [below EXCEPT !.nodes = Put(@, path, done)]

(* A Suspense boundary. Its kids are the content, then the fallback.       *)
Boundary(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(path, element)
        gen == IF mount THEN (IF path \in DOMAIN acc.gens THEN acc.gens[path] ELSE 0) + 1
               ELSE tree[path].gen
        old == IF mount THEN NewNode(element, gen) ELSE tree[path]
        fresh == forced \/ element # old.el
        started == IF mount THEN [acc EXCEPT !.gens = Put(@, path, gen)] ELSE acc
        probe == [started EXCEPT !.susp = FALSE, !.log = <<>>, !.pre = <<>>]
        \* Content is rendered again on every walk through a fallback.
        again == fresh \/ old.showing = "fallback"
        all == Children(probe, path, element.children, again, lanes, 1, FALSE)
        first == IF ReactMajor = 18 THEN all
                 ELSE Children(probe, path, element.children, again, lanes, 1, TRUE)
        shown == [old EXCEPT !.el = element, !.fresh = FALSE, !.hidden = FALSE]
    IN IF ~first.susp \/ first.abort THEN
           LET kids == ChildPaths(first, path, element.children, 1)
               node == [shown EXCEPT !.showing = "content", !.kids = kids,
                                     !.content = kids, !.fallback = <<>>]
           IN [first EXCEPT !.nodes = Put(@, path, node), !.susp = acc.susp,
                            !.log = acc.log \o @, !.pre = acc.pre \o @]
       ELSE IF "transition" \in lanes /\ ~mount /\ old.showing = "content"
               /\ old.content # <<>> THEN
           \* A transition never hides what is on screen: it waits.
           LET spare == Children([probe EXCEPT !.nodes = EmptyFn], path,
                                 element.fallback, TRUE, lanes, -1, FALSE)
           IN [started EXCEPT !.abort = TRUE, !.log = acc.log \o first.log \o spare.log]
       ELSE
           LET kept == IF mount THEN <<>> ELSE old.content
               hidden == FoldSeq(Hide, [probe EXCEPT !.nodes = acc.nodes], kept)
               spare == Children([hidden EXCEPT !.log = <<>>], path, element.fallback,
                                 fresh \/ old.showing = "content", lanes, -1, FALSE)
               others == ChildPaths(spare, path, element.fallback, -1)
               node == [shown EXCEPT !.showing = "fallback", !.kids = kept \o others,
                                     !.content = kept, !.fallback = others]
               after == IF ReactMajor = 18 THEN <<>>
                        ELSE IF mount \/ old.showing = "content" THEN all.log ELSE <<>>
           IN [acc EXCEPT !.nodes = Put(spare.nodes, path, node),
                          !.gens = spare.gens,
                          !.log = @ \o first.log \o spare.log,
                          !.pre = @ \o after]

(* A DOM element: nothing renders, and its ref is the only effect it has.  *)
(* A new one comes only with a render of the component that owns it.        *)
DomNode(acc, path, element, forced, lanes, stop) ==
    LET mount == ~Matches(path, element)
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

Walk(acc, path, element, forced, lanes, stop) ==
    CASE element.type = "$suspense" -> Boundary(acc, path, element, forced, lanes, stop)
      [] element.type = "$host" -> DomNode(acc, path, element, forced, lanes, stop)
      [] OTHER -> Component(acc, path, element, forced, lanes, stop)

RenderTree(root, lanes) == Walk(EmptyWalk, Root, root, FALSE, lanes, FALSE)
=============================================================================

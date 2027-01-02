------------------------ MODULE AnimatePresence ------------------------
(***************************************************************************)
(* AnimatePresence of Motion (framer-motion 15.0.3, tag v15.0.3, commit     *)
(* 98447b3b), with two keyed children, "a" and "b", that a parent adds and  *)
(* removes. Paths are in packages/framer-motion/src/components/             *)
(* AnimatePresence/.                                                        *)
(*                                                                          *)
(* AP (index.tsx). A function component in Motion, a class here. Motion    *)
(* sets state during render (`if (presentChildren !== diffedChildren) {     *)
(* setRenderedChildren(..); setDiffedChildren(..); return null }`), which   *)
(* React.tla cannot say, so the three states live in the world and the      *)
(* render reads them (the render of a class may read the world):            *)
(*   world.rendered  renderedChildren, keys in order                        *)
(*   world.diffed    the version of the parent's children (props.v) that    *)
(*                   diffedChildren holds                                   *)
(*   world.kicks, world.seen  setDiffedChildren([]) of onExit is an update  *)
(*                   (kicks counts them); a render that has seen it         *)
(*                   (seen = kicks) diffs again, as `[] !== presentChildren`*)
(*   world.rver      renderedChildren is a new array each time: a counter   *)
(*   world.gen       a number for each mount of a PresenceChild             *)
(* The render works the diff out from them and from the Map exitComplete    *)
(* (world.ec: "none" no entry, "pending" false, "done" true), which the     *)
(* handlers read and write at once, and hands the result to Flush. Flush's  *)
(* layout effect, which runs in the commit, writes it to the world: a render *)
(* that React drops writes nothing, as with a render-phase update. The      *)
(* class's own state is only `tick`, a counter that onExit's                *)
(* setDiffedChildren([]) bumps to render the component. The layout effect   *)
(* keyed on renderedChildren and the presentKeys is componentDidMount/      *)
(* componentDidUpdate. The effect whose cleanup calls pendingExitComplete   *)
(* is Flush's passive effect keyed on rver: Flush is rendered last, and the *)
(* passive effects of a parent run after those of its children, as those of *)
(* a last sibling do. Mode "sync" or "wait" is the constant Mode.           *)
(* onExitComplete is given.                                                 *)
(*                                                                          *)
(* PC (PresenceChild.tsx): the refs isPresentRef and onExitCompleteRef (the *)
(* layout effect "sync"), the presenceChildren Map (world.pc, one for each  *)
(* mount: key and gen; "none" is no entry), the `useMemo` that sets all     *)
(* entries to false when isPresent changes ("Reset", a component rendered   *)
(* first, with a layout effect: it runs in the commit, before the effects   *)
(* of the child after it, as render does), the effect that removes a child  *)
(* with no registered component ("fallback"). The context's register,       *)
(* onExitComplete and the cleanup of register are below.                    *)
(*                                                                          *)
(* Kid (use-presence.ts): a component with usePresence() and the effect of  *)
(* its JSDoc: `useEffect(() => { !isPresent && setTimeout(safeToRemove,..)  *)
(* }, [isPresent])`. The timer is the task "anim". CleanupAnim is a         *)
(* clearTimeout in the cleanup of that effect; LayoutExit a                 *)
(* useLayoutEffect that calls safeToRemove at once.                         *)
(*                                                                          *)
(* Not modelled: PopChild (popLayout: DOM measures and styles), propagate,  *)
(* custom, initial, presenceAffectsLayout, forceRender, `motion` components *)
(* and their exit animations (a Kid stands for them), the order of          *)
(* children other than a before b, a child with several usePresence users.  *)
(***************************************************************************)
EXTENDS React, FiniteSets

CONSTANTS Mode, CleanupAnim, LayoutExit, Registers, Fixed, MaxEvents

Keys == {"a", "b"}
StartKeys == IF Mode = "wait" THEN {"a"} ELSE Keys
Gens == 0..6
KeyOrder == <<"a", "b">>

\* Sequences of keys.
InSeq(s, k) == \E i \in 1..Len(s) : s[i] = k
IndexOf(s, k) == CHOOSE i \in 1..Len(s) : s[i] = k
InsertAt(s, i0, x) == SubSeq(s, 1, i0) \o <<x>> \o SubSeq(s, i0 + 1, Len(s))
Present(keys) == SelectSeq(KeyOrder, LAMBDA k : k \in keys)

App == Element("Page", [x |-> 0])

World == [rendered |-> Present(StartKeys), diffed |-> 0, kicks |-> 0, seen |-> 0, rver |-> 0,
          gen |-> [k \in Keys |-> 0],
          lastRv |-> 0, lastKeys |-> StartKeys, lastRendered |-> Present(StartKeys),
          lastGen |-> [k \in Keys |-> 0],
          flips |-> [k \in Keys |-> [g \in Gens |-> 0]],      \* changes of isPresent, for Fixed
          lastPresent |-> [k \in Keys |-> [g \in Gens |-> TRUE]],
          ec |-> [k \in Keys |-> "none"],               \* exitComplete
          exiting |-> {},                               \* exitingComponents
          pending |-> FALSE,                            \* pendingExitComplete.current
          ap |-> {},                                    \* the AP instance, in a set so that worlds compare
          mounted |-> FALSE,
          pc |-> [k \in Keys |-> [g \in Gens |-> "none"]],
          ref |-> [k \in Keys |-> [g \in Gens |-> [present |-> TRUE, has |-> FALSE]]],
          runs |-> [k \in Keys |-> 0], cur |-> [k \in Keys |-> 0],
          animating |-> [k \in Keys |-> FALSE],
          events |-> 0, closed |-> FALSE,
          fired |-> 0, badFire |-> FALSE, premature |-> FALSE, remounted |-> FALSE]

----------------------------------------------------------------------------
\* The loop of the render: `for (const child of renderedChildren)`.
RECURSIVE Walk(_, _, _, _)
Walk(rendered, present, i, acc) ==
    IF i > Len(rendered) THEN acc
    ELSE LET child == rendered[i]
             acc2 == IF ~InSeq(present, child)
                     THEN [next |-> InsertAt(acc.next, acc.ins, child), ins |-> acc.ins + 1,
                           exiting |-> Append(acc.exiting, child)]
                     ELSE [acc EXCEPT !.ins = IndexOf(present, child) + Len(acc.exiting)]
         IN Walk(rendered, present, i + 1, acc2)

\* The updater of the model: `tick` counts renders that onExit asks for.
Derive(fn, value, arg) == IF fn = "inc" THEN value + 1 ELSE value

\* The diff of the render, from the Walk above: what `setRenderedChildren` gets.
\* Returns [rendered, exiting, diffs].
DiffOf(props, w) ==
    LET present == Present(props.keys)
        d == Walk(w.rendered, present, 1, [next |-> present, ins |-> 0, exiting |-> <<>>])
    IN IF \A i \in 1..Len(d.exiting) : w.ec[d.exiting[i]] = "done" THEN present
       ELSE IF Mode = "wait" THEN d.exiting ELSE d.next

NeedsDiff(props, w) == props.v # w.diffed \/ w.kicks > w.seen

----------------------------------------------------------------------------
APSelf(w) == CHOOSE x \in w.ap : TRUE
Kick(w) == IF w.mounted THEN <<Update(APSelf(w), "tick", "inc", 0)>> ELSE <<>>

\* The part of `onExit` of index.tsx that is the same for every call, run
\* for the key k. Returns [w, ups].
OnExit(k, w) ==
    IF k \in w.exiting THEN [w |-> w, ups |-> <<>>]                 \* exitingComponents.current.has(key)
    ELSE IF w.ec[k] = "none" /\ ~Fixed THEN [w |-> w, ups |-> <<>>]   \* !exitComplete.has(key)
    ELSE LET ec2 == [w.ec EXCEPT ![k] = "done"]
             w2 == [w EXCEPT !.exiting = @ \cup {k}, !.ec = ec2]
             every == \A j \in Keys : ec2[j] # "pending"
         IN IF every
            THEN [w |-> [w2 EXCEPT !.pending = TRUE, !.kicks = @ + 1],
                  ups |-> Kick(w)]                           \* setDiffedChildren([])
            ELSE [w |-> w2, ups |-> <<>>]

\* context.onExitComplete(childId) of an exiting render: presenceChildren.set(id, true),
\* and the callback if nothing is incomplete.
SafeToRemove(k, g, ep, w) ==
    IF Fixed /\ ep # w.flips[k][g] THEN [w |-> w, ups |-> <<>>]      \* Fixed: a call of an earlier exit does nothing
    ELSE OnExit(k, [w EXCEPT !.pc[k][g] = "done"])

----------------------------------------------------------------------------
View(type, props, state, w) ==
    IF type = "Page" THEN
        Output(<<IF state.open THEN Element("AP", [keys |-> state.keys, v |-> state.v]) ELSE Hole>>,
               <<>>,
               IF ~state.open THEN {}
               ELSE IF w.events >= MaxEvents THEN {}
               ELSE IF Mode = "wait" THEN {"showA", "showB", "hide", "rerender", "close"}
               ELSE {"toggleA", "toggleB", "rerender", "close"})
    ELSE IF type = "AP" THEN
        LET need == NeedsDiff(props, w)
            rendered == IF need THEN DiffOf(props, w) ELSE w.rendered
            rv == IF need THEN w.rver + 1 ELSE w.rver
            entered(k) == InSeq(rendered, k) /\ ~InSeq(w.rendered, k)
            gen == [k \in Keys |-> IF entered(k) THEN w.gen[k] + 1 ELSE w.gen[k]]
        IN Output([i \in 1..Len(rendered) |->
                       KeyedElement("PC", rendered[i],
                                    [k |-> rendered[i], g |-> gen[rendered[i]],
                                     isPresent |-> rendered[i] \in props.keys])]
                   \o <<KeyedElement("Flush", "flush",
                                     [rend |-> rendered, v |-> props.v, ke |-> w.kicks,
                                      gen |-> gen, rv |-> rv])>>, <<>>, {})
    ELSE IF type = "PC" THEN
        LET ep == w.flips[props.k][props.g]
                  + (IF props.isPresent # w.lastPresent[props.k][props.g] THEN 1 ELSE 0)
            kid == [k |-> props.k, g |-> props.g, isPresent |-> props.isPresent, ep |-> ep]
        IN Output(<<Element("Reset", kid), Element("Kid", kid)>>,
               <<PassiveEffect("fallback", <<props.isPresent>>),
                 EveryRender(LayoutEffect("sync", <<>>))>>, {})
    ELSE IF type = "Reset" THEN
        Output(<<>>, <<LayoutEffect("reset", <<props.isPresent>>)>>, {})
    ELSE IF type = "Kid" THEN
        Output(<<>>,
               IF ~Registers THEN <<>>              \* no usePresence, no motion component
               ELSE <<PassiveEffect("register", <<>>),
                      IF LayoutExit THEN LayoutEffect("exit", <<props.isPresent>>)
                      ELSE PassiveEffect("exit", <<props.isPresent>>),
                      LayoutEffect("life", <<>>)>>, {})
    ELSE Output(<<>>, <<EveryRender(LayoutEffect("persist", <<>>)), PassiveEffect("flush", <<props.rv>>)>>, {})

Hooks(type, props) ==
    IF type = "Page" THEN [open |-> TRUE, keys |-> StartKeys, v |-> 0]
    ELSE IF type = "AP"
    THEN ClassState([tick |-> 0],
                    {"componentDidMount", "componentDidUpdate", "componentWillUnmount"})
    ELSE [x |-> 0]

----------------------------------------------------------------------------
\* The layout effect of AP:
\*   for each rendered child: if not present, exitComplete.set(key, false) unless
\*   it is true; else exitComplete.delete(key), exitingComponents.delete(key).
LayoutSync(rendered, keys, w) ==
    LET RECURSIVE F(_, _, _)
        F(ec, ex, i) ==
            IF i > Len(rendered) THEN [ec |-> ec, ex |-> ex]
            ELSE LET k == rendered[i]
                 IN IF k \notin keys
                    THEN F(IF ec[k] # "done" THEN [ec EXCEPT ![k] = "pending"] ELSE ec, ex, i + 1)
                    ELSE F([ec EXCEPT ![k] = "none"], ex \ {k}, i + 1)
        r == F(w.ec, w.exiting, 1)
    IN [w EXCEPT !.ec = r.ec, !.exiting = r.ex]

AnyPc(k, g, w) == w.pc[k][g] # "none"

Act(type, action, ctx, w) ==
    LET s == ctx.state p == ctx.props IN
    IF type = "Page" THEN
        CASE action[1] = "event" /\ action[2] \in {"toggleA", "toggleB"} ->
               LET k == IF action[2] = "toggleA" THEN "a" ELSE "b"
               IN Result([w EXCEPT !.events = @ + 1],
                         <<Set(ctx.self, "keys", IF k \in s.keys THEN s.keys \ {k} ELSE s.keys \cup {k}),
                           Set(ctx.self, "v", s.v + 1)>>, <<>>)
          [] action[1] = "event" /\ action[2] \in {"showA", "showB", "hide"} ->
               Result([w EXCEPT !.events = @ + 1],
                      <<Set(ctx.self, "keys", CASE action[2] = "showA" -> {"a"}
                                                [] action[2] = "showB" -> {"b"}
                                                [] OTHER -> {}),
                        Set(ctx.self, "v", s.v + 1)>>, <<>>)
          [] action = <<"event", "rerender">> ->
               Result([w EXCEPT !.events = @ + 1], <<Set(ctx.self, "v", s.v + 1)>>, <<>>)
          [] action = <<"event", "close">> ->
               Result([w EXCEPT !.events = @ + 1, !.closed = TRUE], <<Set(ctx.self, "open", FALSE)>>, <<>>)
    ELSE IF type = "AP" THEN
        CASE action = <<"componentDidMount">> ->
               Nothing([w EXCEPT !.ap = {ctx.self}, !.mounted = TRUE,
                                 !.lastRv = w.rver, !.lastKeys = p.keys,
                                 !.lastRendered = w.rendered, !.lastGen = w.gen])
          [] action[1] = "componentDidUpdate" ->
               \* A child that was rendered and present, and is present, is still rendered.
               LET lost == \E k \in Keys : InSeq(w.lastRendered, k) /\ k \in w.lastKeys /\ k \in p.keys
                                            /\ ~InSeq(w.rendered, k)
                   w1 == IF lost THEN [w EXCEPT !.remounted = TRUE] ELSE w
                   changed == w.rver # w.lastRv \/ p.keys # w.lastKeys
                   w2 == IF changed THEN LayoutSync(w.rendered, p.keys, w1) ELSE w1
               IN Nothing([w2 EXCEPT !.lastRv = w.rver, !.lastKeys = p.keys,
                                     !.lastRendered = w.rendered, !.lastGen = w.gen])
          [] action = <<"componentWillUnmount">> -> Nothing([w EXCEPT !.mounted = FALSE])
    ELSE IF type = "Flush" THEN
        CASE action = <<"setup", "persist">> ->     \* the render-phase updates, in the commit
               Nothing([w EXCEPT !.rendered = p.rend, !.diffed = p.v, !.seen = p.ke,
                                 !.rver = p.rv, !.gen = p.gen])
          [] action = <<"cleanup", "persist">> -> Nothing(w)
          [] action = <<"setup", "flush">> -> Nothing(w)
          [] action = <<"cleanup", "flush">> ->      \* const callback = pendingExitComplete.current; callback?.()
               IF w.pending /\ ~(Fixed /\ \E k \in Keys : w.ec[k] = "pending")
               THEN Nothing([w EXCEPT !.pending = FALSE, !.fired = @ + 1,
                                      !.badFire = @ \/ \E k \in Keys : w.ec[k] = "pending"])
               ELSE Nothing(w)
    ELSE IF type = "PC" THEN
        LET k == p.k g == p.g IN
        CASE action = <<"setup", "sync">> ->      \* isPresentRef.current = isPresent; onExitCompleteRef.current = ..
               Nothing([w EXCEPT !.ref[k][g] = [present |-> p.isPresent, has |-> ~p.isPresent]])
          [] action = <<"cleanup", "sync">> -> Nothing(w)
          [] action = <<"setup", "fallback">> ->  \* !isPresent && !presenceChildren.size && onExitComplete()
               IF ~p.isPresent /\ ~AnyPc(k, g, w)
               THEN LET r == OnExit(k, w) IN Result(r.w, r.ups, <<>>)
               ELSE Nothing(w)
          [] action = <<"cleanup", "fallback">> -> Nothing(w)
    ELSE IF type = "Reset" THEN
        LET k == p.k g == p.g IN
        CASE action = <<"setup", "reset">> ->     \* presenceChildren.forEach((_, key) => set(key, false))
               LET w1 == IF AnyPc(k, g, w) THEN [w EXCEPT !.pc[k][g] = "pending"] ELSE w
               IN Nothing(IF p.isPresent # w.lastPresent[k][g]
                          THEN [w1 EXCEPT !.flips[k][g] = @ + 1, !.lastPresent[k][g] = p.isPresent]
                          ELSE w1)
          [] action = <<"cleanup", "reset">> -> Nothing(w)
    ELSE IF type = "Kid" THEN
        LET k == p.k g == p.g IN
        CASE action = <<"setup", "register">> ->  \* register(id): presenceChildren.set(id, false)
               Nothing([w EXCEPT !.pc[k][g] = "pending"])
          [] action = <<"cleanup", "register">> ->
               \* presenceChildren.delete(id); !isPresentRef.current && !size && onExitCompleteRef.current?.()
               LET w1 == [w EXCEPT !.pc[k][g] = "none"]
               IN IF ~w.ref[k][g].present /\ w.ref[k][g].has
                  THEN LET r == OnExit(k, w1) IN Result(r.w, r.ups, <<>>)
                  ELSE Nothing(w1)
          [] action = <<"setup", "exit">> ->
               IF p.isPresent THEN Nothing(w)
               ELSE IF LayoutExit
                    THEN LET r == SafeToRemove(k, g, p.ep, [w EXCEPT !.animating[k] = FALSE])
                         IN Result(r.w, r.ups, <<>>)
                    ELSE LET run == w.runs[k] + 1
                         IN Result([w EXCEPT !.runs[k] = run, !.cur[k] = run, !.animating[k] = TRUE],
                                   <<>>, <<Task("anim", run)>>)
          [] action = <<"cleanup", "exit">> ->
               IF CleanupAnim /\ ~LayoutExit /\ ~p.isPresent
               THEN Cancel(Nothing([w EXCEPT !.animating[k] = FALSE]), {Task("anim", w.cur[k])})
               ELSE Nothing(w)
          [] action = <<"setup", "life">> -> Nothing(w)
          [] action = <<"cleanup", "life">> ->   \* the Kid unmounts while its exit runs
               Nothing([w EXCEPT !.premature = @ \/ (w.animating[k] /\ ~w.closed)])
          [] action[1] = "task" ->
               LET run == action[3]
                   w1 == [w EXCEPT !.animating[k] = IF run = w.cur[k] THEN FALSE ELSE @]
                   r == SafeToRemove(k, g, p.ep, w1)
               IN Result(r.w, r.ups, <<>>)
    ELSE Nothing(w)

----------------------------------------------------------------------------
Settled == Quiescent /\ tasks = <<>>

\* At rest, no child is left on screen that the parent removed.
NoZombies ==
    Settled => \A p \in Instances("PC") : PropsOf(p).isPresent

\* At rest, AnimatePresence shows exactly the children it was given.
ShowsPresent ==
    Settled => \A a \in Instances("AP") :
        {PropsOf(p).k : p \in Instances("PC")} = PropsOf(a).keys

\* A child that is rendered and stays present is not dropped (and so remounted).
NoRemount == ~world.remounted

\* A child is not removed while its exit animation still runs.
NoPrematureRemoval == ~world.premature

\* onExitComplete does not fire while an exit is incomplete.
NoEarlyExitComplete == ~world.badFire

\* Once every exit is complete, onExitComplete has been called.
NoLostExitComplete == Settled => ~world.pending

NeverFires == world.fired = 0
NeverExits == \A p \in Instances("PC") : PropsOf(p).isPresent

Small == Bounded(5, 5)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].props, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=======================================================================

------------------------- MODULE ValtioSnapshot -------------------------
(***************************************************************************)
(* valtio 2.3.2, src/react.ts (useSnapshot) over src/vanilla.ts            *)
(* (subscribe), for a component that reads one property of the state:      *)
(*                                                                         *)
(*   function Snap() {                                                     *)
(*     const snap = useSnapshot(state, { sync });                          *)
(*     return <Show v={snap.a} />;       // `b` is never read              *)
(*   }                                                                     *)
(*                                                                         *)
(* useSnapshot is useSyncExternalStore(subscribe, getSnapshot) where       *)
(*   subscribe = cb => { const unsub = vanillaSubscribe(state, cb, sync);  *)
(*                       cb(); return unsub; }                             *)
(*   getSnapshot = () => snapshot(state), except after the render, where   *)
(*     it returns lastSnapshot.current if isChanged(last, next, affected)  *)
(*     says no tracked property changed.                                   *)
(*   useLayoutEffect(() => { lastSnapshot.current = currSnapshot });       *)
(* vanillaSubscribe batches: the first change schedules a microtask, which *)
(* calls cb unless the unsubscribe function ran first; sync = TRUE calls   *)
(* cb inside the write.                                                    *)
(*                                                                         *)
(* The store changes from outside React (async code, a timer): Env. One    *)
(* write changes `a` or `b`. A batched notification is delivered by a      *)
(* separate step, at any time before or after React's own steps.           *)
(*                                                                         *)
(* With Thrower, a plain sync listener that throws is subscribed first:    *)
(* notifyUpdate calls the listeners in a forEach, so the ones after it do  *)
(* not run, and the write throws into the caller. That is so for sync and  *)
(* for batched listeners that come after it.                               *)
(*                                                                         *)
(* Modelled: the subscribe effect and its cleanup, the callback() after    *)
(* subscribing, the isChanged shortcut for tracked `a` and untracked `b`,  *)
(* lastSnapshot, sync and batched notification, StrictMode, unmount.       *)
(* Approximated: render reads the store (the render-time getSnapshot);     *)
(* lastSnapshot is the store at commit, so a change between a render and   *)
(* its commit is not modelled. React's own uSES checks (after subscribing  *)
(* and before a transition commits) are not modelled: getSnapshot reads a  *)
(* ref, and Apply cannot, see the report.                                  *)
(* Left out: nested proxies and versions, proxy-compare, ops.              *)
(***************************************************************************)
EXTENDS React, FiniteSets, Naturals

CONSTANTS Sync,     \* useSnapshot(state, { sync: true })
          Thrower,  \* a vanilla subscribe(state, fn, true) listener that throws, added first
          Isolate,  \* TRUE: a throwing listener does not stop the ones after it (the fix)
          Broken,   \* TRUE: drop the cb() after subscribing (a sanity run, not valtio)
          MaxWrites

App == Element("App", NoProps)

\* a, b: the proxy's properties. active: the vanilla listeners that were not
\* unsubscribed, as [id, self]. pending: listeners with a microtask scheduled.
\* last: lastSnapshot.current of each Snap, as [self, a]. next: id counter.
World == [a |-> 0, b |-> 0, writes |-> 0, toggles |-> 0,
          active |-> {}, pending |-> {}, last |-> {}, next |-> 1]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Snap", NoProps) ELSE Hole>>, <<>>,
                IF w.toggles < 2 THEN {"toggle"} ELSE {})
    ELSE IF type = "Snap"
    THEN Output(<<Element("Show", [v |-> w.a])>>,
                <<EveryRender(LayoutEffect("last", <<>>)),
                  PassiveEffect("sub", <<>>)>>, {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [open |-> TRUE] ELSE [tick |-> 0]

Updaters(fn, value, arg) == value + 1   \* forceStoreRerender: only the tick

\* callback() of useSyncExternalStore: re-render if getSnapshot() changed.
\* isChanged looks at `a` only.
Notify(w, self) ==
    IF \E l \in w.last : l.self = self /\ l.a # w.a
    THEN <<Update(self, "tick", "inc", 0)>> ELSE <<>>

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           Result([w EXCEPT !.toggles = @ + 1], <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      \* useLayoutEffect(() => { lastSnapshot.current = currSnapshot })
      [] action = <<"setup", "last">> ->
           Nothing([w EXCEPT !.last = {l \in @ : l.self # ctx.self} \cup {[self |-> ctx.self, a |-> w.a]}])
      [] action = <<"cleanup", "last">> -> Nothing(w)
      \* subscribe(): vanillaSubscribe(state, callback, sync); callback()
      [] action = <<"setup", "sub">> ->
           LET w1 == [w EXCEPT !.active = @ \cup {[id |-> w.next, self |-> ctx.self]},
                               !.next = @ + 1]
           IN IF Broken THEN Nothing(w1) ELSE Result(w1, Notify(w, ctx.self), <<>>)
      \* the returned unsub: isListenerActive = false; removeListener()
      [] action = <<"cleanup", "sub">> ->
           Nothing([w EXCEPT !.active = {l \in @ : l.self # ctx.self}])
      [] OTHER -> Nothing(w)

\* Async code writes to the proxy. With sync, the listener runs inside the
\* write. Otherwise it schedules one microtask. At most one Snap is mounted,
\* so at most one listener is active.
Write(w, p) ==
    LET w1 == [w EXCEPT !.writes = @ + 1, !.a = IF p = "a" THEN (@ + 1) % 2 ELSE @,
                        !.b = IF p = "b" THEN @ + 1 ELSE @]
    IN IF Thrower /\ ~Isolate
       THEN Nothing(w1)   \* listeners.forEach stops at the throw, so Snap's listener
                          \* does not run or schedule its microtask; the write throws
       ELSE IF Sync
       THEN Result(w1, IF w1.active = {} THEN <<>>
                       ELSE Notify(w1, (CHOOSE l \in w1.active : TRUE).self), <<>>)
       ELSE Nothing([w1 EXCEPT !.pending = @ \cup {l.id : l \in w1.active}])

Changes(w) ==
    {Write(w, p) : p \in IF w.writes < MaxWrites THEN {"a", "b"} ELSE {}} \cup
    \* a microtask runs: the listener calls callback unless it was unsubscribed
    {LET live == \E l \in w.active : l.id = id
         self == IF live THEN (CHOOSE l \in w.active : l.id = id).self ELSE <<>>
     IN Result([w EXCEPT !.pending = @ \ {id}],
               IF live THEN Notify(w, self) ELSE <<>>, <<>>) : id \in w.pending}

\* At rest, with no notification on its way, the screen shows the store's `a`.
ShowsA ==
    (Quiescent /\ world.pending = {}) =>
        \A p \in Instances("Show") : PropsOf(p).v = world.a

\* One vanilla listener for each mounted Snap, and none for an unmounted one.
NoLeak ==
    Quiescent => Cardinality(world.active) = Cardinality(Instances("Snap"))

Small == Bounded(2, 1)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     shows |-> {PropsOf(p) : p \in Instances("Show")},
     world |-> world]
====

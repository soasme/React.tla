------------------------- MODULE ReduxSubscription -------------------------
(***************************************************************************)
(* react-redux 9.3.3: Provider's root Subscription and the components that *)
(* read the store with useSelector. Source: src/components/Provider.tsx,   *)
(* src/utils/Subscription.ts, src/hooks/useSelector.ts.                    *)
(*                                                                         *)
(*   <Provider store={store}>        // store may change                   *)
(*     <Item slot=1 />  <Item slot=2 /> (comes and goes)                   *)
(*   </Provider>                                                           *)
(*   function Item() { const n = useSelector(s => s.n); ... }              *)
(*                                                                         *)
(* Provider: contextValue = useMemo(createSubscription(store), [store]);   *)
(*   previousState = useMemo(store.getState, [store]);                     *)
(*   useLayoutEffect(() => {                                               *)
(*     subscription.onStateChange = subscription.notifyNestedSubs;         *)
(*     subscription.trySubscribe();                                        *)
(*     if (previousState !== store.getState()) subscription.notifyNestedSubs(); *)
(*     return () => { subscription.tryUnsubscribe();                       *)
(*                    subscription.onStateChange = undefined; };           *)
(*   }, [contextValue, previousState]);                                    *)
(* useSelector: useSyncExternalStore(subscription.addNestedSub, getSnapshot) *)
(*   addNestedSub: trySubscribe() (amount++, store.subscribe if first),    *)
(*     listeners.subscribe(cb); its cleanup: remove, tryUnsubscribe().     *)
(*                                                                         *)
(* useSyncExternalStore is written out, since React.tla's built-in one has *)
(* no subscribe: subscribe effect, then (React's updateStoreInstance) an   *)
(* effect that stores the rendered value and re-checks the store; a        *)
(* listener forces a render when its last committed value differs.         *)
(* Approximations: the value a render read is taken from the layout effect *)
(* of its child (`shown`); previousState is the store value when App       *)
(* rendered; one Provider; the swap of a store gives a new Subscription    *)
(* (a new contextValue); the order of the listeners is not modelled        *)
(* (every listener of a notification is told in one step).                 *)
(* Left out: connect, serverState, selectors, batch (a no-op).             *)
(* Broken = TRUE drops React's re-check after subscribing (a sanity run).  *)
(***************************************************************************)
EXTENDS React, FiniteSets, Naturals, Sequences

CONSTANTS LayoutDispatch,  \* Item 1 dispatches in a layout effect when it mounts
          PassiveDispatch, \* Item 1 dispatches in a passive effect when it mounts
          Broken, MaxSwaps, MaxWrites

Subs == 0..MaxSwaps

NewSub(k) == [store |-> k, self |-> 0, amount |-> 0, ss |-> 0, onSC |-> 0, lst |-> {}]

\* n: the two stores' values. subs: the Subscription of each contextValue.
\* shown, inst: [store, v] a slot's Show committed (layout), and inst.value (passive).
\* selfs: [slot, self] of the mounted listeners.
World == [n |-> [k \in 1..2 |-> 0], writes |-> 0, swaps |-> 0, toggles |-> 0, closed |-> 0,
          subs |-> [i \in Subs |-> NewSub(1)],
          shown |-> [s \in 1..2 |-> [store |-> 0, v |-> 0]],
          inst |-> [s \in 1..2 |-> [store |-> 0, v |-> 0]],
          selfs |-> {}]

RECURSIVE ToSeq(_)
ToSeq(S) == IF S = {} THEN <<>>
            ELSE LET x == CHOOSE x \in S : TRUE IN <<x>> \o ToSeq(S \ {x})

SelfOf(w, s) == (CHOOSE p \in w.selfs : p.slot = s).self

\* notifyNestedSubs of subscription i: each listener checks its getSnapshot.
Told(w, i) ==
    {Update(SelfOf(w, s), "tick", "inc", 0) :
        s \in {s \in w.subs[i].lst :
                 /\ \E p \in w.selfs : p.slot = s
                 /\ w.inst[s].store # 0
                 /\ w.n[w.inst[s].store] # w.inst[s].v}}

\* store.dispatch(action) on store k: the root subscriptions that are
\* subscribed to the store and have onStateChange set.
Fire(w, k) ==
    UNION {Told(w, i) : i \in {i \in Subs : w.subs[i].ss = 1 /\ w.subs[i].store = k
                                           /\ w.subs[i].onSC = 1}}

StoreDispatch(w, k) ==
    LET w1 == [w EXCEPT !.n[k] = @ + 1, !.writes = @ + 1]
    IN Result(w1, ToSeq(Fire(w1, k)), <<>>)

Hooks(type, props) ==
    IF type = "App" THEN [si |-> 1, two |-> 0, open |-> 1]
    ELSE [tick |-> 0]

App == Element("App", NoProps)

View(type, props, state, w) ==
    IF type = "App" THEN
        Output(<<IF state.open = 1
                 THEN Element("Provider", [store |-> state.si, v |-> w.swaps,
                                           prev |-> w.n[state.si], two |-> state.two])
                 ELSE Hole>>, <<>>,
               {e \in {"swap", "toggle", "close", "dispatch"} :
                  CASE e = "swap" -> w.swaps < MaxSwaps
                    [] e = "toggle" -> w.toggles < 2
                    [] e = "close" -> w.closed = 0
                    [] e = "dispatch" -> w.writes < MaxWrites /\ state.open = 1})
    ELSE IF type = "Provider" THEN
        Output(<<Element("Item", [slot |-> 1, sub |-> props.v, store |-> props.store]),
                 IF props.two = 1
                 THEN Element("Item", [slot |-> 2, sub |-> props.v, store |-> props.store])
                 ELSE Hole>>,
               <<LayoutEffect("prov", <<props.v>>)>>, {})
    ELSE IF type = "Item" THEN
        Output(<<Element("Show", [slot |-> props.slot, store |-> props.store,
                                  v |-> w.n[props.store]])>>,
               <<PassiveEffect("sub", <<props.sub>>),
                 EveryRender(PassiveEffect("inst", <<>>)),
                 LayoutEffect("ld", <<>>), PassiveEffect("pd", <<>>)>>, {})
    ELSE IF type = "Show" THEN
        Output(<<>>, <<EveryRender(LayoutEffect("shown", <<>>))>>, {})
    ELSE Output(<<>>, <<>>, {})

Updaters(fn, value, arg) == (value + 1) % 5   \* only the tick: forceStoreRerender always renders, so the count must not wrap early

Act(type, action, ctx, w) ==
    LET p == ctx.props
        sb == IF type = "Provider" \/ type = "Item" THEN w.subs[p.v] ELSE NewSub(1) IN
    CASE
      \* Provider's layout effect, setup
      type = "Provider" /\ action = <<"setup", "prov">> ->
           LET s0 == w.subs[p.v]
               s1 == [s0 EXCEPT !.onSC = 1]                       \* onStateChange = notifyNestedSubs
               s2 == IF s1.self = 0                               \* trySubscribe()
                     THEN [s1 EXCEPT !.self = 1, !.amount = @ + 1, !.ss = 1] ELSE s1
               w1 == [w EXCEPT !.subs[p.v] = s2]
           IN IF p.prev # w.n[p.store]
              THEN Result(w1, ToSeq(Told(w1, p.v)), <<>>)         \* notifyNestedSubs()
              ELSE Nothing(w1)
      [] type = "Provider" /\ action = <<"cleanup", "prov">> ->
           LET s0 == w.subs[p.v]
               s1 == IF s0.self = 1 THEN [s0 EXCEPT !.self = 0, !.amount = @ - 1] ELSE s0
               s2 == IF s1.ss = 1 /\ s1.amount = 0 THEN [s1 EXCEPT !.ss = 0, !.lst = {}] ELSE s1
           IN Nothing([w EXCEPT !.subs[p.v] = [s2 EXCEPT !.onSC = 0]])
      \* Item: subscribe = addNestedSub
      [] type = "Item" /\ action = <<"setup", "sub">> ->
           LET s0 == w.subs[p.sub]
               s1 == [s0 EXCEPT !.amount = @ + 1, !.ss = 1, !.lst = @ \cup {p.slot}]
           IN Nothing([w EXCEPT !.subs[p.sub] = s1,
                                !.selfs = {q \in @ : q.slot # p.slot}
                                          \cup {[slot |-> p.slot, self |-> ctx.self]}])
      [] type = "Item" /\ action = <<"cleanup", "sub">> ->
           LET s0 == w.subs[p.sub]
               s1 == [s0 EXCEPT !.lst = @ \ {p.slot}, !.amount = @ - 1]
               s2 == IF s1.ss = 1 /\ s1.amount = 0 THEN [s1 EXCEPT !.ss = 0, !.lst = {}] ELSE s1
           IN Nothing([w EXCEPT !.subs[p.sub] = s2])
      \* updateStoreInstance: inst.value = the rendered value; re-check the store
      [] type = "Item" /\ action = <<"setup", "inst">> ->
           LET w1 == [w EXCEPT !.inst[p.slot] = w.shown[p.slot]]
           IN IF ~Broken /\ w.n[p.store] # w.shown[p.slot].v
              THEN Result(w1, <<Update(ctx.self, "tick", "inc", 0)>>, <<>>)
              ELSE Nothing(w1)
      [] type = "Item" /\ action = <<"setup", "ld">> ->
           IF LayoutDispatch /\ p.slot = 1 /\ w.writes < MaxWrites
           THEN StoreDispatch(w, p.store) ELSE Nothing(w)
      [] type = "Item" /\ action = <<"setup", "pd">> ->
           IF PassiveDispatch /\ p.slot = 1 /\ w.writes < MaxWrites
           THEN StoreDispatch(w, p.store) ELSE Nothing(w)
      [] type = "Show" /\ action = <<"setup", "shown">> ->
           Nothing([w EXCEPT !.shown[p.slot] = [store |-> p.store, v |-> p.v]])
      \* App's handlers
      [] type = "App" /\ action = <<"event", "swap">> ->
           Result([w EXCEPT !.swaps = @ + 1,
                            !.subs[w.swaps + 1] = NewSub(3 - ctx.state.si)],
                  <<Set(ctx.self, "si", 3 - ctx.state.si)>>, <<>>)
      [] type = "App" /\ action = <<"event", "toggle">> ->
           Result([w EXCEPT !.toggles = @ + 1], <<Set(ctx.self, "two", 1 - ctx.state.two)>>, <<>>)
      [] type = "App" /\ action = <<"event", "close">> ->
           Result([w EXCEPT !.closed = 1], <<Set(ctx.self, "open", 0)>>, <<>>)
      [] type = "App" /\ action = <<"event", "dispatch">> ->
           IF w.writes < MaxWrites THEN StoreDispatch(w, ctx.state.si) ELSE Nothing(w)
      [] OTHER -> Nothing(w)

\* The store changes outside React (a socket, a timer): either store.
Changes(w) ==
    IF w.writes >= MaxWrites THEN {}
    ELSE {StoreDispatch(w, k) : k \in 1..2}

\* At rest each Item shows the value of the store it reads.
ShowsStore ==
    Quiescent => \A p \in Instances("Show") : PropsOf(p).v = world.n[PropsOf(p).store]

\* At rest the subscriptions match the mounted components: the current
\* subscription holds the store once, with one listener for each Item, and every
\* other subscription holds nothing. Nothing is subscribed when Provider is gone.
NoLeak ==
    Quiescent =>
      LET live == {PropsOf(p).v : p \in Instances("Provider")}
          slots == {PropsOf(p).slot : p \in Instances("Item")}
      IN \A i \in Subs :
           IF i \in live
           THEN /\ world.subs[i].ss = 1
                /\ world.subs[i].lst = slots
                /\ world.subs[i].amount = 1 + Cardinality(slots)
           ELSE /\ world.subs[i].ss = 0
                /\ world.subs[i].lst = {}
                /\ world.subs[i].amount = 0

Small == Bounded(2, 1)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     shows |-> {PropsOf(p) : p \in Instances("Show")},
     n |-> world.n, writes |-> world.writes, selfs |-> world.selfs, subs |-> world.subs, inst |-> world.inst, shown |-> world.shown]
====

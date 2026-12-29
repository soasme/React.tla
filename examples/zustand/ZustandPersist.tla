------------------------- MODULE ZustandPersist -------------------------
(***************************************************************************)
(* zustand v5.1.1, persist middleware with an asynchronous storage, as a   *)
(* Next.js page uses it: skipHydration: true and a rehydrate() in an       *)
(* effect. Source: src/middleware/persist.ts and src/react.ts.             *)
(*                                                                         *)
(*   const useStore = create(persist(set => ({a: 0, b: 0}),                *)
(*     { name, storage: asyncStorage, skipHydration: true }));             *)
(*   function Page() {                                                     *)
(*     const mem = useStore(s => s);          // useSyncExternalStore      *)
(*     const [ready, setReady] = useState(false);                          *)
(*     useEffect(() => {                                                   *)
(*       const off = useStore.persist.onFinishHydration(() => setReady(true));*)
(*       useStore.persist.rehydrate();                                     *)
(*       return off;                                                       *)
(*     }, []);                                                             *)
(*     return <button onClick={() => useStore.setState({a: mem.a + 1})}>   *)
(*   }                                                                     *)
(*                                                                         *)
(* World: mem (the store's state), storage (what the storage holds), hv    *)
(* (hydrationVersion), hydrating (hasHydrated is false), listening (the    *)
(* onFinishHydration listener is registered), clicks, cleared, hasHydrated.             *)
(***************************************************************************)
EXTENDS React, Naturals

CONSTANT Clear   \* TRUE: the page also offers a button that calls clearStorage()
CONSTANT Fixed   \* TRUE: the two changes that make the invariants hold (see docs/bugs-found/zustand.md)

App == Element("Page", NoProps)

Defaults == [a |-> 0, b |-> 0]
Saved    == [a |-> 5, b |-> 7]          \* what an earlier visit stored

World == [mem |-> Defaults, storage |-> Saved, hv |-> 0, hydrating |-> FALSE,
          listening |-> FALSE, clicks |-> 0, cleared |-> FALSE, dirty |-> FALSE, hasHydrated |-> FALSE]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("hydrate", <<>>)>>,
           (IF w.clicks < 2 THEN {"inc"} ELSE {}) \cup
           (IF Clear /\ ~w.cleared THEN {"clear"} ELSE {}))

Hooks(type, props) ==
    WithHooks([ready |-> 0], <<UseSyncExternalStore("mem", <<>>)>>)

\* getSnapshot: selector(api.getState()) with the identity selector.
Snapshot(name, w, props) == w.mem

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "hydrate">> ->
           \* onFinishHydration(cb); rehydrate() -> hydrate(): ++hydrationVersion,
           \* hasHydrated = false, then storage.getItem(name).then(...)   (persist.ts hydrate)
           LET v == w.hv + 1
           IN Result([w EXCEPT !.hv = v, !.hydrating = TRUE, !.hasHydrated = FALSE, !.listening = TRUE],
                     <<>>, <<Task("getItem", <<v, w.storage>>)>>)
      [] action = <<"cleanup", "hydrate">> ->
           Nothing([w EXCEPT !.listening = FALSE])         \* the unsubscribe returned by the effect
      [] action = <<"event", "inc">> /\ w.clicks >= 2 -> Nothing(w)   \* the bound: a stale button does nothing
      [] action = <<"event", "clear">> /\ w.cleared -> Nothing(w)
      [] action = <<"event", "inc">> ->
           \* api.setState(partial): set(...), then setItem() with partialize(get())
           LET next == [w.mem EXCEPT !.a = @ + 1]
           IN IF Fixed /\ ~w.hasHydrated   \* Fixed: do not write over what has not been read yet
              THEN Nothing([w EXCEPT !.mem = next, !.clicks = @ + 1, !.dirty = TRUE])
              ELSE Nothing([w EXCEPT !.mem = next, !.storage = next, !.clicks = @ + 1])
      [] action = <<"event", "clear">> ->
           \* persist.clearStorage(): ++hydrationVersion; storage.removeItem(name)
           IF Fixed /\ w.hydrating   \* Fixed: the dropped hydration still ends the loading state
           THEN Result([w EXCEPT !.hv = @ + 1, !.storage = <<>>, !.cleared = TRUE,
                                 !.hydrating = FALSE, !.listening = FALSE],
                       <<Set(ctx.self, "ready", 1)>>, <<>>)
           ELSE Nothing([w EXCEPT !.hv = @ + 1, !.storage = <<>>, !.cleared = TRUE])
      [] action[1] = "task" ->
           \* the .then chain of hydrate(): drops itself when currentVersion !== hydrationVersion
           LET v == action[3][1]
               persisted == action[3][2]
               merged == IF persisted = <<>> THEN w.mem
                         ELSE [f \in {"a", "b"} |-> persisted[f]]   \* default merge: persisted wins
           IN IF v # w.hv
              THEN Nothing(w)
              ELSE Result([w EXCEPT !.mem = merged, !.hydrating = FALSE, !.hasHydrated = TRUE, !.listening = FALSE,
                                    !.storage = IF Fixed /\ w.dirty THEN merged ELSE @,
                                    !.dirty = FALSE],
                          IF w.listening THEN <<Set(ctx.self, "ready", 1)>> ELSE <<>>,
                          <<>>)

(* At rest, what the page shows is what a reload would show. *)
ScreenIsSaved ==
    (Quiescent /\ tasks = <<>> /\ ~world.cleared) => world.mem = world.storage

(* Nothing the user did not touch is erased from storage: only `a` is edited. *)
UntouchedFieldSurvives ==
    (Quiescent /\ tasks = <<>> /\ ~world.cleared) => world.storage.b = Saved.b

(* A gate waiting for onFinishHydration is released once no hydration is in flight. *)
NotStuckLoading ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Page") : StateOf(p).ready = 1

Small == Bounded(2, 4)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=========================================================================

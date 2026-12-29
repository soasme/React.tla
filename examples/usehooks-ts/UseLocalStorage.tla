--------------------------- MODULE UseLocalStorage ---------------------------
(***************************************************************************)
(* useLocalStorage of usehooks-ts 3.1.1 (src/useLocalStorage/               *)
(* useLocalStorage.ts) in a component whose key changes, with another tab   *)
(* that writes the same keys:                                               *)
(*                                                                          *)
(*   const [value, setValue] = useLocalStorage(key, 0);                     *)
(*   useEffect(() => { track(key, value) }, [key, value]);                  *)
(*                                                                          *)
(* The hook, in the order of its lines:                                     *)
(*   const [storedValue, setStoredValue] = useState(() => readValue())      *)
(*   const setValue = useEventCallback(v => {                               *)
(*     localStorage.setItem(key, ...); setStoredValue(v);                   *)
(*     window.dispatchEvent(new StorageEvent('local-storage', { key })) })  *)
(*   useEffect(() => { setStoredValue(readValue()) }, [key])    // "sync"   *)
(*   useEventListener('storage', handleStorageChange)       // "storage"    *)
(*   useEventListener('local-storage', handleStorageChange) // "local"      *)
(*   handleStorageChange = e => { if (e.key && e.key !== key) return;       *)
(*                                setStoredValue(readValue()) }             *)
(*                                                                          *)
(* The store holds a number for each of two keys, 0 meaning absent, which   *)
(* reads as the initial value 0. `vkey` is a ghost field: the key whose     *)
(* stored value `value` holds. Only the consumer effect "track" and the     *)
(* invariants read it. A handler is the latest committed one, as in         *)
(* useEventListener's ref, so the closure's key is the latest committed key.*)
(* A storage event reaches the component only while its listener is on      *)
(* (`storageOn`), after the passive effects of the mount have run.          *)
(*                                                                          *)
(* No fix is modelled. Not modelled: JSON, serializers, initializeWithValue, removeValue, a     *)
(* storage that throws, the server render.                                  *)
(***************************************************************************)
EXTENDS React

App == Element("Counter", NoProps)

World == [store |-> [k \in 1..2 |-> 0],
          storageOn |-> 0,      \* 'storage' listeners attached
          localOn |-> 0,        \* 'local-storage' listeners attached
          switches |-> 0, sets |-> 0, remotes |-> 0,
          torn |-> FALSE]       \* track(key, value) ran with another key's value

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("sync", <<state.key>>),
             PassiveEffect("storage", <<>>),
             PassiveEffect("local", <<>>),
             PassiveEffect("track", <<state.key, state.value>>)>>,
           {"switch", "set", "remote1", "remote2"})

Hooks(type, props) == [key |-> 1, value |-> 0, vkey |-> 1]

\* What the component holds after reading the store for `key`.
Read(ctx, w, key) ==
    <<Set(ctx.self, "value", w.store[key]), Set(ctx.self, "vkey", key)>>

Act(type, action, ctx, w) ==
    LET key == ctx.state.key
    IN CASE action = <<"event", "switch">> ->            \* the key prop changes
              IF w.switches >= 1 THEN Nothing(w)
              ELSE Result([w EXCEPT !.switches = @ + 1],
                          <<Set(ctx.self, "key", 3 - key)>>, <<>>)
         [] action = <<"setup", "sync">> ->
              Result(w, Read(ctx, w, key), <<>>)
         [] action = <<"cleanup", "sync">> -> Nothing(w)
         [] action = <<"setup", "storage">> -> Nothing([w EXCEPT !.storageOn = @ + 1])
         [] action = <<"cleanup", "storage">> -> Nothing([w EXCEPT !.storageOn = @ - 1])
         [] action = <<"setup", "local">> -> Nothing([w EXCEPT !.localOn = @ + 1])
         [] action = <<"cleanup", "local">> -> Nothing([w EXCEPT !.localOn = @ - 1])
         [] action = <<"setup", "track">> ->
              Nothing([w EXCEPT !.torn = @ \/ ctx.state.vkey # ctx.state.key])
         [] action = <<"cleanup", "track">> -> Nothing(w)
         \* setValue(old => old + 1): reads the store, writes it, sets state,
         \* and the 'local-storage' event sets the state again from the store.
         [] action = <<"event", "set">> ->
              IF w.sets >= 2 THEN Nothing(w)
              ELSE LET w2 == [w EXCEPT !.sets = @ + 1,
                                       !.store[key] = w.store[key] + 1]
                   IN Result(w2, Read(ctx, w2, key)
                                 \o IF w.localOn > 0 THEN Read(ctx, w2, key) ELSE <<>>,
                             <<>>)
         \* Another tab writes key 1 or 2; this tab hears it if 'storage' is on.
         [] action \in {<<"event", "remote1">>, <<"event", "remote2">>} ->
              LET k == IF action = <<"event", "remote1">> THEN 1 ELSE 2
                  w2 == [w EXCEPT !.remotes = @ + 1, !.store[k] = w.store[k] + 1]
              IN IF w.remotes >= 2 THEN Nothing(w)
                 ELSE IF w.storageOn > 0 /\ k = key
                 THEN Result(w2, Read(ctx, w2, key), <<>>)
                 ELSE Nothing(w2)

\* At rest, what the component holds is what storage holds for its key.
ShowsStoredValue ==
    Quiescent =>
        \A p \in Instances("Counter") :
            StateOf(p).value = world.store[StateOf(p).key]

\* An effect that depends on the key and the value never sees one key with
\* the value of another.
NeverTorn == ~world.torn

Small == Bounded(2, 0)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     world |-> world,
     log |-> log]
=============================================================================

------------------------- MODULE ValtioSnapCache -------------------------
(***************************************************************************)
(* valtio 2.3.2, src/vanilla.ts, snapshot() and createSnapshotDefault.     *)
(* snapshot(proxy) is cached for each version of the proxy:                *)
(*                                                                         *)
(*   const cache = snapCache.get(target)                                   *)
(*   if (cache?.[0] === version) return cache[1]                           *)
(*   const snap = Object.create(...)                                       *)
(*   snapCache.set(target, [version, snap])      // before it is filled    *)
(*   Reflect.ownKeys(target).forEach(key => {                              *)
(*     const value = Reflect.get(target, key)    // runs a getter          *)
(*     Object.defineProperty(snap, key, { value, ... }) })                 *)
(*   return snap                                                           *)
(*                                                                         *)
(* The state is { x, get y() { ...may throw... }, z }. A write makes the   *)
(* getter throw (a nested object became null) or stop throwing, and each   *)
(* write is a new version. A component calls snapshot(state) in a click    *)
(* handler, as `useSnapshot` and `snapshot()` do on render or on a read    *)
(* in an event. Each call either throws or returns a snapshot, and         *)
(* `got` records which keys that snapshot has.                             *)
(*                                                                         *)
(* This needs a write to a cache outside React by a read. A render can not *)
(* do that in React.tla (Render has no result for the world), so the read  *)
(* is a click handler. Left out: nested proxies, the version counter's     *)
(* propagation, listeners.                                                 *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences

CONSTANT Fixed   \* TRUE: set the cache only after the snapshot is complete

App == Element("Page", NoProps)

AllKeys == {"x", "y", "z"}

\* ver: version of the proxy. broken: the getter throws. cache: snapCache's
\* [version, snapshot keys]. got: the result of each snapshot() call.
World == [ver |-> 1, broken |-> FALSE, cache |-> [ver |-> 0, keys |-> {}],
          got |-> <<>>, writes |-> 0, clicks |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF w.clicks < 3 THEN {"snapshot"} ELSE {})

Hooks(type, props) == [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "snapshot">> /\ w.clicks < 3 ->
           LET w1 == [w EXCEPT !.clicks = @ + 1]
           IN IF w.cache.ver = w.ver
              THEN Nothing([w1 EXCEPT !.got = @ \o <<[threw |-> FALSE, keys |-> w.cache.keys]>>])   \* cache hit
              ELSE IF ~w.broken
              THEN Nothing([w1 EXCEPT !.cache = [ver |-> w.ver, keys |-> AllKeys],
                                      !.got = @ \o <<[threw |-> FALSE, keys |-> AllKeys]>>])
              ELSE \* x is copied, then the getter of y throws
                   Nothing([w1 EXCEPT
                              !.cache = IF Fixed THEN @ ELSE [ver |-> w.ver, keys |-> {"x"}],
                              !.got = @ \o <<[threw |-> TRUE, keys |-> {}]>>])
      [] OTHER -> Nothing(w)

\* state.user = null makes the getter throw; state.user = {...} fixes it.
Writes(w) ==
    IF w.writes >= 2 THEN {}
    ELSE {Nothing([w EXCEPT !.ver = @ + 1, !.writes = @ + 1, !.broken = ~@])}

\* A snapshot that is returned has every key of the state.
Complete ==
    \A i \in DOMAIN world.got : world.got[i].threw \/ world.got[i].keys = AllKeys

Small == Bounded(1, 1)

Brief == [got |-> world.got, world |-> world]
====

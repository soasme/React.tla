------------------------------- MODULE Swr --------------------------------
(***************************************************************************)
(* The request bookkeeping of useSWR in SWR 2.5.1: one key, a fetcher      *)
(* that can succeed or fail, deduplication, revalidation on mount and on   *)
(* focus, mutate with and without data, optimistic data, and responses     *)
(* that arrive in any order.                                               *)
(*                                                                         *)
(* Source: src/index/use-swr.ts and src/_internal/utils/mutate.ts of      *)
(* https://github.com/vercel/swr/tree/v2.5.1                               *)
(* (7173e55b2a175dee455612c5fa067383345c392f). The line numbers in the     *)
(* comments are those of that tag. No code is copied; each case of Do      *)
(* says what the real code does at that line.                              *)
(*                                                                         *)
(* The page is           <Parent>                                          *)
(*                         {HasReader && <Reader/>}   useSWR(key)          *)
(*                         <Todo/>                    useSWR(key, fetcher) *)
(*                       </Parent>                                         *)
(* Both hooks read the shared cache through useSyncExternalStore. The      *)
(* cache, FETCH, MUTATION and the timestamp counter are module level in   *)
(* SWR, so they are in the world.                                          *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    HasReader,       \* a second hook on the same key that has no fetcher
    MaxEvents,       \* clicks, focus events and mutate calls in all
    FixStaleError,   \* a failed request that is no longer the latest ignores its error
    FixOrphan,       \* mutate asks the first hook that has a fetcher
    FixClear         \* mutate with data also drops FETCH[key]

App == Element("Parent", [none |-> 0])

\* data = 0 stands for undefined; every version the server serves is >= 1.
World ==
    [ cache  |-> [data |-> 0, err |-> FALSE, val |-> FALSE, c |-> 0],  \* data, error, isValidating, _c
      fetch  |-> 0,         \* FETCH[key][1], the startAt of the request in the table; 0 = none
      mstart |-> 0,         \* MUTATION[key][0]; 0 = no mutation yet on this key
      mend   |-> 0,         \* MUTATION[key][1]; 0 = a mutation is in flight
      ts     |-> 0,         \* getTimestamp()
      server |-> 1,         \* what the API holds
      revs   |-> {},        \* EVENT_REVALIDATORS[key]: the hooks that are subscribed
      res    |-> {},        \* the settled requests, [s, ok, v]; FETCH holds their promise
      okAt   |-> 0, failAt |-> 0,   \* startAt of the latest request that succeeded / failed
      n      |-> 0 ]        \* events used

Max(a, b) == IF a > b THEN a ELSE b

\* What the hook shows; the store's snapshot is the cache entry.
ShowsData(p) == StateOf(p).cache.data

(***************************************************************************)
(* revalidate(opts), use-swr.ts:476-707.                                    *)
(***************************************************************************)
\* The part after the await, for the request `s`. `started` is
\* shouldStartNewRequest. ok = FALSE is the catch block.
Settle(w, s, ok, v, started) ==
    LET c == w.cache
        clean == IF started /\ ok THEN <<Task("clean", s)>> ELSE <<>>   \* use-swr.ts:585 setTimeout(cleanupState, dedupingInterval)
        mutated == w.mstart # 0 /\ (s <= w.mstart \/ s <= w.mend \/ w.mend = 0)   \* use-swr.ts:620-625
    IN IF ok
       THEN IF w.fetch # s                         \* use-swr.ts:594 FETCH[key] is another request or gone: return false, no state change
            THEN [w |-> w, tasks |-> clean]
            ELSE IF mutated                        \* use-swr.ts:620-629 a mutation began after the request started, or is running
                 THEN [w |-> [w EXCEPT !.cache = [c EXCEPT !.val = FALSE, !.err = FALSE]],
                       tasks |-> clean]
                 ELSE [w |-> [w EXCEPT !.cache = [c EXCEPT !.data = v, !.err = FALSE, !.val = FALSE]],
                       tasks |-> clean]
       ELSE LET cleared == IF w.fetch = s THEN 0 ELSE w.fetch           \* use-swr.ts:651 cleanupState()
                stale == FixStaleError /\ w.fetch # s
            IN IF stale
               THEN [w |-> [w EXCEPT !.fetch = cleared], tasks |-> <<>>]
               ELSE [w |-> [w EXCEPT !.fetch = cleared,   \* use-swr.ts:659 finalState.error = err; no FETCH check in the catch block
                                     !.cache = [c EXCEPT !.err = TRUE, !.val = FALSE]],   \* use-swr.ts:706 setCache(finalState)
                     tasks |-> <<>>]

\* The request left on the table for `s` is settled: its promise is kept for
\* the dedupe interval, so a hook that joins it continues at once.
Joined(w, s) == CHOOSE r \in w.res : r.s = s

\* hasFetcher: the hook was given a fetcher. unmounted: its unmountedRef.
Revalidate(w, dedupe, hasFetcher, unmounted) ==
    IF ~hasFetcher \/ unmounted THEN [w |-> w, tasks |-> <<>>]             \* use-swr.ts:479-486 return false
    ELSE IF w.fetch # 0 /\ dedupe                                          \* use-swr.ts:496 shouldStartNewRequest = false
         THEN IF \E r \in w.res : r.s = w.fetch
              THEN LET r == Joined(w, w.fetch) IN Settle(w, r.s, r.ok, r.v, FALSE)
              ELSE [w |-> w, tasks |-> <<>>]       \* resolves with the request it joined
         ELSE LET s == w.ts + 1
                  c == w.cache
              IN [w |-> [w EXCEPT !.ts = s,
                                  !.fetch = s,                              \* use-swr.ts:566 FETCH[key] = [fetcher(), getTimestamp()]
                                  !.cache = [c EXCEPT !.val = TRUE]],       \* use-swr.ts:550 setCache(initialState)
                  tasks |-> <<Task("ok", <<s, w.server>>), Task("fail", <<s, w.server>>)>>]

\* The hook that mutate asks to revalidate: EVENT_REVALIDATORS[key][0] (mutate.ts:110).
\* The Reader mounts first, so its layout effect subscribes first. With
\* FixOrphan, mutate asks the first hook that has a fetcher.
First(w) ==
    IF "Reader" \in w.revs /\ ~FixOrphan THEN "Reader"
    ELSE IF "Todo" \in w.revs THEN "Todo"
    ELSE "none"

\* startRevalidate() of mutate.ts:99-117, with revalidate not false.
StartRevalidate(w) ==
    LET first == First(w)
        w1 == [w EXCEPT !.fetch = 0]                                       \* mutate.ts:107 delete FETCH[key]
    IN IF first = "Todo" THEN Revalidate(w1, FALSE, TRUE, FALSE)          \* mutate.ts:110 revalidators[0](MUTATE_EVENT)
       ELSE [w |-> w1, tasks |-> <<>>]            \* the Reader's revalidate returns false: no fetcher

(***************************************************************************)
(* The components.                                                         *)
(***************************************************************************)

Hooks(type, props) ==
    CASE type = "Parent" -> [open |-> TRUE]
      [] OTHER -> WithHooks([none |-> 0], <<UseSyncExternalStore("cache", <<>>)>>)

GetSnapshot(name, w, props) == w.cache

View(type, props, state, w) ==
    CASE type = "Parent" ->
           Output(IF state.open
                  THEN (IF HasReader THEN <<Element("Reader", NoProps), Element("Todo", NoProps)>>
                        ELSE <<Element("Todo", NoProps)>>)
                  ELSE <<>>,
                  <<>>,
                  IF state.open THEN {"toggle"} ELSE {"toggle", "clear"})   \* clear only while the page is closed
      [] type = "Reader" -> Output(<<>>, <<LayoutEffect("sub", <<>>)>>, {})
      [] type = "Todo" ->
           Output(<<>>, <<LayoutEffect("sub", <<>>)>>,
                  {"focus", "mutate", "write", "writeFail"})

Use(w) == [w EXCEPT !.n = @ + 1]

\* What a revalidate(...) call gives back, as a result of Do.
Out(ctx, r, ups) == Result(r.w, ups, r.tasks)

\* The mutation ends (mutate.ts:203 MUTATION[key][1] = getTimestamp()) and the
\* hooks are told (mutate.ts:206 startRevalidate()).
EndMutation(ctx, w) ==
    LET w1 == [w EXCEPT !.ts = @ + 1, !.mend = w.ts + 1]
    IN Out(ctx, StartRevalidate(w1), <<>>)

Act(type, action, ctx, w) ==
  IF action[1] = "event" /\ w.n >= MaxEvents THEN Nothing(w)      \* the budget of events is spent
  ELSE
  CASE type = "Parent" ->
         CASE action = <<"event", "toggle">> ->
                Result(Use(w), <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
           [] action = <<"event", "clear">> ->
                \* mutate(key, undefined, { revalidate: false }), the documented way to empty the cache
                Nothing([Use(w) EXCEPT !.ts = @ + 2, !.mstart = w.ts + 1, !.mend = w.ts + 2,
                                       !.fetch = IF FixClear THEN 0 ELSE @,
                                       !.cache = [@ EXCEPT !.data = 0, !.err = FALSE]])
           [] OTHER -> Nothing(w)
    [] type = "Reader" ->
         CASE action = <<"setup", "sub">> ->       \* use-swr.ts:836 subscribeCallback(key, EVENT_REVALIDATORS, ...)
                Nothing([w EXCEPT !.revs = @ \cup {"Reader"}])
           [] action = <<"cleanup", "sub">> ->
                Nothing([w EXCEPT !.revs = @ \ {"Reader"}])
           [] OTHER -> Nothing(w)
    [] type = "Todo" ->
         LET unmounted == ReadRef(ctx, "unmounted", FALSE)
             c == w.cache
             committed == IF c.c = 0 THEN c.data ELSE c.c     \* mutate.ts:140 committedData
         IN CASE action = <<"setup", "sub">> ->
                  LET w1 == [w EXCEPT !.revs = @ \cup {"Todo"}]
                      up == <<SetRef(ctx.self, "unmounted", FALSE)>>      \* use-swr.ts:839 unmountedRef.current = false
                  IN IF w.fetch # 0 THEN Result(w1, up, <<>>)            \* use-swr.ts:850 if (!FETCH[key])
                     ELSE IF c.data = 0 THEN Out(ctx, Revalidate(w1, TRUE, TRUE, FALSE), up)   \* use-swr.ts:853 softRevalidate()
                     ELSE Result(w1, up, <<Task("raf", 0)>>)              \* use-swr.ts:857 rAF(softRevalidate)
            [] action = <<"cleanup", "sub">> ->                           \* use-swr.ts:864 unmountedRef.current = true; unsubEvents()
                  Result([w EXCEPT !.revs = @ \ {"Todo"}], <<SetRef(ctx.self, "unmounted", TRUE)>>, <<>>)
            [] action = <<"task", "raf", 0>> ->
                  Out(ctx, Revalidate(w, TRUE, TRUE, unmounted), <<>>)
            [] action = <<"event", "focus">> ->                           \* use-swr.ts:807-815 FOCUS_EVENT -> softRevalidate()
                  Out(ctx, Revalidate(Use(w), TRUE, TRUE, unmounted), <<>>)
            [] action = <<"event", "mutate">> ->                          \* mutate(key), no data: mutate.ts:119
                  Out(ctx, StartRevalidate(Use(w)), <<>>)
            [] action = <<"event", "write">> \/ action = <<"event", "writeFail">> ->
                  \* mutate(key, asyncWrite, { optimisticData }), mutate.ts:121-219
                  LET s == w.ts + 1
                      okWrite == action = <<"event", "write">>
                      version == IF okWrite THEN w.server + 1 ELSE w.server
                      w1 == [Use(w) EXCEPT !.ts = s, !.mstart = s, !.mend = 0,      \* mutate.ts:130 MUTATION[key] = [ts, 0]
                                           !.server = version,
                                           !.cache = [@ EXCEPT !.data = committed + 1,   \* mutate.ts:149 set({ data: optimisticData, _c })
                                                               !.c = committed]]
                  IN Result(w1, <<>>, <<Task(IF okWrite THEN "wok" ELSE "wfail", <<s, version, committed>>)>>)
            [] action[1] = "task" /\ action[2] = "wok" ->
                  LET s == action[3][1]
                  IN IF w.mstart # s THEN Nothing(w)                          \* mutate.ts:175 another mutation began: return data
                     ELSE EndMutation(ctx, [w EXCEPT !.cache = [c EXCEPT !.data = action[3][2], !.err = FALSE, !.c = 0]])  \* mutate.ts:197 populate
            [] action[1] = "task" /\ action[2] = "wfail" ->
                  LET s == action[3][1]
                  IN IF w.mstart # s THEN Nothing(w)
                     ELSE EndMutation(ctx, [w EXCEPT !.cache = [c EXCEPT !.data = action[3][3], !.c = 0]])   \* mutate.ts:184 rollback
            [] action[1] = "task" /\ action[2] \in {"ok", "fail"} ->
                  LET ok == action[2] = "ok"
                      s == action[3][1]
                      v == IF ok THEN action[3][2] ELSE 0
                      w0 == [w EXCEPT !.res = @ \cup {[s |-> s, ok |-> ok, v |-> v]},
                                      !.okAt = IF ok THEN Max(@, s) ELSE @,
                                      !.failAt = IF ok THEN @ ELSE Max(@, s)]
                  IN Cancel(Out(ctx, Settle(w0, s, ok, v, TRUE), <<>>),
                            {Task(IF ok THEN "fail" ELSE "ok", action[3])})
            [] action[1] = "task" /\ action[2] = "clean" ->                   \* use-swr.ts:585 cleanupState() after dedupingInterval
                  Nothing(IF w.fetch = action[3] THEN [w EXCEPT !.fetch = 0] ELSE w)
            [] OTHER -> Nothing(w)
    [] OTHER -> Nothing(w)

(***************************************************************************)
(* What must hold. Each is checked when React and the network are idle.    *)
(***************************************************************************)
Rest == Quiescent /\ tasks = <<>>

\* isValidating is false when no request is in flight.
NoStuckSpinner == Rest => \A p \in Instances("Todo") : ~StateOf(p).cache.val

\* The error on screen is that of the latest request, not of one a newer
\* request has replaced.
ErrorIsCurrent == Rest => \A p \in Instances("Todo") : StateOf(p).cache.err => world.failAt > world.okAt

\* Data on screen is what the server holds, unless the request failed.
ShowsServerData ==
    Rest => \A p \in Instances("Todo") :
        ~StateOf(p).cache.err /\ StateOf(p).cache.data # 0 => StateOf(p).cache.data = world.server

\* A mounted hook that has a fetcher and no error does not sit on an empty cache.
NotEmpty ==
    Rest => \A p \in Instances("Todo") : ~StateOf(p).cache.err => StateOf(p).cache.data # 0

Small == Bounded(3, 6)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
=============================================================================

--------------------------- MODULE TanstackQuery ---------------------------
(***************************************************************************)
(* One useQuery({ queryKey, queryFn }) of @tanstack/react-query 5.109.0:   *)
(* the fetch, cancel and retry state machine of one Query, the            *)
(* QueryObserver that watches it (subscribe, unsubscribe, result), and     *)
(* the effect order of useBaseQuery. The queryFn answers with the version  *)
(* the server held when the call was made, and may fail.                   *)
(*                                                                         *)
(* Source: https://github.com/TanStack/query at the tag                    *)
(* @tanstack/react-query@5.109.0 (9d9909666f9da3b25e944b85fac9c3d2d9255546)*)
(* packages/query-core/src/{query,queryObserver,retryer,queryClient}.ts    *)
(* and packages/react-query/src/useBaseQuery.ts. No code is copied; each   *)
(* case says what the real code does and where.                            *)
(*                                                                         *)
(* The page is   <Parent>                                                  *)
(*                 {open && <Q gen/>}      Q: useQuery(...)                *)
(*               </Parent>                                                 *)
(* Q renders <Screen data status fetchStatus/> from getOptimisticResult.   *)
(* Parent has three handlers: toggle (mount or unmount Q), mutate (a       *)
(* mutation succeeded on the server, then invalidateQueries(key)), and     *)
(* focus (focusManager.setFocused(true)). Q has refetch().                 *)
(*                                                                         *)
(* World = the module level state: the Query, its Retryer, the Observer,   *)
(* and the server. Everything asynchronous (the queryFn answering, the     *)
(* retry delay) is a step of Env, because a Query outlives the component.  *)
(***************************************************************************)
EXTENDS React, Naturals

CONSTANTS
    StaleZero,    \* staleTime: 0 (TRUE, the default) or Infinity (FALSE)
    Retry,        \* the retry option: how many retries (0 or 1)
    UsesSignal,   \* the queryFn reads context.signal
    MaxEvents,    \* toggles, mutates, focus events and refetches in all
    FixInvalidate,\* 0: as written. 1: an observer gets a trailing fetch when it was invalidated
                  \* during a fetch. 2: also a query without observer stays invalidated
    FixRetry      \* subscribing continues a retry that an unmount cancelled

App == Element("Parent", NoProps)

\* data = 0 stands for undefined, a version of the server is >= 1.
\* q is query.state, rev the revertState (has = FALSE: undefined).
\* r is the Retryer: st is "none" (no fetch in flight) or "pending"; act is
\* what it waits for: the queryFn ("fn") or the retry delay ("sleep"); v is
\* the version the queryFn call was made against; rc is isRetryCancelled;
\* fails the failureCount; invDuring: invalidate() was called during it.
\* obs: gen identifies the QueryObserver of the mounted Q. sub = it has
\* listeners; att = it is in query.observers; cur = #currentResult.
\* invAt: the server version of the latest invalidation. hi: the highest
\* version the query ever held. rcErr: the error on the query came from a
\* retry that an unmount cancelled. lost: that error was written while an
\* observer was attached.
World ==
    [ q    |-> [data |-> 0, st |-> "pending", fs |-> "idle", inv |-> FALSE,
               rev |-> [has |-> FALSE, data |-> 0, st |-> "pending", inv |-> FALSE]],
      r    |-> [st |-> "none", act |-> "none", v |-> 0, rc |-> FALSE, fails |-> 0, invDuring |-> FALSE],
      consumed |-> FALSE,
      obs  |-> [gen |-> 0, sub |-> FALSE, att |-> FALSE,
                cur |-> [data |-> 0, st |-> "pending", fs |-> "idle"]],
      sv |-> 1, invAt |-> 0, hi |-> 0, rcErr |-> FALSE, lost |-> FALSE, n |-> 0 ]

\* isStale(query, options), query.ts:572 and queryObserver.ts:966: no data is
\* stale, an invalidated query is stale, otherwise staleTime decides.
IsStale(q) == q.data = 0 \/ q.inv \/ StaleZero

\* shouldFetchOnMount (queryObserver.ts shouldLoadOnMount, shouldFetchOn):
\* no data, or data and refetchOnMount = true with a stale query.
ShouldFetchOnMount(q) == q.data = 0 \/ IsStale(q)

\* createResult (queryObserver.ts): the query's state, except that an
\* observer without listeners shows the fetching state of a fetch that its
\* subscribe is about to start (_optimisticResults).
CreateResult(w) ==
    LET q == w.q
        opt == ~w.obs.sub /\ ShouldFetchOnMount(q)
    IN [data |-> q.data,
        st |-> IF opt /\ q.data = 0 THEN "pending" ELSE q.st,
        fs |-> IF opt THEN "fetching" ELSE q.fs]

\* #dispatch (query.ts): the new state, and the observers in query.observers
\* run updateResult. The store snapshot is the observer's #currentResult.
SetQ(w, q) ==
    LET w1 == [w EXCEPT !.q = q, !.hi = IF q.data > @ THEN q.data ELSE @]
    IN IF w1.obs.att THEN [w1 EXCEPT !.obs.cur = CreateResult(w1)] ELSE w1

\* observer.updateResult()
UpdateResult(w) == [w EXCEPT !.obs.cur = CreateResult(w)]

(***************************************************************************)
(* The retryer and Query.fetch.                                            *)
(***************************************************************************)

\* A new retryer calls the queryFn at once (retryer.ts start -> run).
NewRetryer(w) ==
    [w EXCEPT !.r = [st |-> "pending", act |-> "fn", v |-> w.sv, rc |-> FALSE, fails |-> 0,
                     invDuring |-> FALSE],
              !.consumed = UsesSignal]                          \* query.ts:796 abortSignalConsumed = false, then queryFn reads signal

\* the "fetch" action and the retryer of Query.fetch, query.ts:714-955. The
\* revertState is the state before the action (query.ts:842).
StartFetch(w) ==
    LET q == w.q
        rev == [has |-> TRUE, data |-> q.data, st |-> q.st, inv |-> q.inv]
        q1 == IF q.fs = "idle"
              THEN [q EXCEPT !.fs = "fetching", !.st = IF q.data = 0 THEN "pending" ELSE @]   \* fetchState(), query.ts:1067; dispatched at query.ts:849
              ELSE q
        w1 == [w EXCEPT !.rcErr = FALSE]
    IN NewRetryer(SetQ(w1, [q1 EXCEPT !.rev = rev]))

\* Query.fetch(options, { cancelRefetch }), query.ts:720-733.
QFetch(w, cancelRefetch) ==
    IF w.q.fs # "idle"                                          \* query.ts:720 a fetch is running
    THEN IF w.q.data # 0 /\ cancelRefetch
         THEN StartFetch(w)                                     \* query.ts:725-727 cancel({ silent: true }), then a new fetch
         ELSE IF w.r.st = "pending"
              THEN [w EXCEPT !.r.rc = FALSE]                    \* query.ts:728-732 continueRetry(); return the promise
              ELSE StartFetch(w)
    ELSE StartFetch(w)

\* The fetch ends with data: retryer resolved, setData() -> "success" action,
\* query.ts:897 and the reducer at query.ts:996. Then the retryer is gone (query.ts:947).
Succeed(w, v) ==
    LET q == w.q
        r == w.r
        att == w.obs.att
        \* the fixes: an invalidation made during the fetch is not forgotten
        keep == IF att THEN FixInvalidate >= 1 /\ r.invDuring
                ELSE FixInvalidate = 2 /\ r.invDuring
        done == [w EXCEPT !.r = [@ EXCEPT !.st = "none", !.act = "none", !.invDuring = FALSE],
                          !.rcErr = FALSE]
        w1 == SetQ(done, [q EXCEPT !.data = v, !.st = "success", !.fs = "idle",
                                   !.inv = keep, !.rev.has = FALSE])
    IN IF keep /\ att THEN QFetch(w1, TRUE) ELSE w1              \* the fix: a trailing fetch for an observer

\* The fetch ends with an error: retryer rejected, "error" action,
\* the reducer at query.ts:1016. The retryer is gone.
Fail(w, byCancelledRetry) ==
    LET q == w.q
        done == [w EXCEPT !.r = [@ EXCEPT !.st = "none", !.act = "none", !.invDuring = FALSE],
                          !.rcErr = byCancelledRetry,
                          !.lost = @ \/ (byCancelledRetry /\ w.obs.att)]
    IN SetQ(done, [q EXCEPT !.st = "error", !.fs = "idle", !.inv = TRUE])

\* The queryFn rejected (retryer.ts:244-285): retry unless the retry was
\* cancelled or the budget is spent.
Rejected(w) ==
    LET r == w.r
        shouldRetry == r.fails < Retry
    IN IF r.rc \/ ~shouldRetry
       THEN Fail(w, r.rc /\ shouldRetry)                         \* retryer.ts:262-264 reject(error)
       ELSE [w EXCEPT !.r = [@ EXCEPT !.fails = @ + 1, !.act = "sleep"]]   \* retryer.ts:271-274 onFail, sleep(delay)

\* The retry delay ended (retryer.ts:274-287).
Slept(w) ==
    IF w.r.rc THEN Fail(w, TRUE)                                 \* retryer.ts:282-283 reject(error)
    ELSE [w EXCEPT !.r = [@ EXCEPT !.act = "fn", !.v = w.sv],    \* run() again, with the server as it is now
                   !.consumed = UsesSignal]

\* Query.removeObserver of the last observer, query.ts:641-665.
RemoveObserver(w) ==
    LET w1 == [w EXCEPT !.obs.att = FALSE]
    IN IF w.r.st # "pending" THEN w1
       ELSE IF w.consumed                                        \* query.ts:651 abortSignalConsumed
            THEN LET q == w1.q
                     rv == q.rev
                     q1 == IF rv.has
                           THEN [q EXCEPT !.data = rv.data, !.st = rv.st, !.inv = rv.inv, !.fs = "idle"]
                           ELSE [q EXCEPT !.fs = "idle"]         \* query.ts:860-865 setState({ ...revertState, fetchStatus: 'idle' })
                 IN SetQ([w1 EXCEPT !.r = [@ EXCEPT !.st = "none", !.act = "none", !.invDuring = FALSE]], q1)
            ELSE [w1 EXCEPT !.r.rc = TRUE]                       \* query.ts:657 cancelRetry()

(***************************************************************************)
(* queryClient.invalidateQueries({ queryKey }), queryClient.ts:499-527.        *)
(***************************************************************************)
Invalidate(w) ==
    LET w1 == IF w.q.inv THEN w ELSE SetQ(w, [w.q EXCEPT !.inv = TRUE])        \* query.ts:691 invalidate()
        w2 == [w1 EXCEPT !.r.invDuring = IF w1.q.fs # "idle" THEN TRUE ELSE @]
    IN IF w2.obs.att THEN QFetch(w2, TRUE) ELSE w2                              \* refetchQueries({ type: 'active' }), cancelRefetch: true (queryClient.ts:511, 548-560)

(***************************************************************************)
(* The components.                                                         *)
(***************************************************************************)

Hooks(type, props) ==
    IF type = "Parent" THEN [open |-> FALSE, gen |-> 0]
    ELSE IF type = "Screen" THEN [x |-> 0]
    ELSE WithHooks([x |-> 0], <<UseSyncExternalStore("obs", <<>>)>>)

\* getSnapshot() = observer.getCurrentResult(), of this Q's observer.
GetSnapshot(name, w, props) ==
    IF "gen" \in DOMAIN props /\ w.obs.gen = props.gen THEN w.obs.cur ELSE <<>>

Budget(w) == w.n < MaxEvents

View(type, props, state, w) ==
    IF type = "Parent"
    THEN Output(IF state.open THEN <<Element("Q", [gen |-> state.gen])>> ELSE <<>>,
                <<>>,
                IF Budget(w) THEN {"toggle", "mutate", "focus"} ELSE {})
    ELSE IF type = "Q"
    THEN \* getOptimisticResult(defaultedOptions) in render, useBaseQuery.ts:104
         LET res == CreateResult(w)
         IN Output(<<Element("Screen", res)>>,
                   <<EveryRender(PassiveEffect("opts", <<>>)),      \* useEffect(() => observer.setOptions(...))
                     PassiveEffect("sub", <<>>)>>,                  \* the subscribe of useSyncExternalStore
                   IF Budget(w) THEN {"refetch"} ELSE {})
    ELSE Output(<<>>, <<>>, {})

Use(w) == [w EXCEPT !.n = @ + 1]

Act(type, action, ctx, w) ==
  IF action[1] = "event" /\ w.n >= MaxEvents THEN Nothing(w)      \* the budget of events is spent
  ELSE
  CASE type = "Parent" ->
         CASE action = <<"event", "toggle">> ->
                IF ctx.state.open
                THEN Result(Use(w), <<Set(ctx.self, "open", FALSE)>>, <<>>)
                ELSE \* the QueryObserver is built by the first render of Q
                     LET g == ctx.state.gen + 1
                         w1 == [Use(w) EXCEPT !.obs = [gen |-> g, sub |-> FALSE, att |-> FALSE,
                                                       cur |-> [data |-> 0, st |-> "pending", fs |-> "idle"]]]
                     IN Result([w1 EXCEPT !.obs.cur = CreateResult(w1)],
                               <<Set(ctx.self, "open", TRUE), Set(ctx.self, "gen", g)>>, <<>>)
           [] action = <<"event", "mutate">> ->
                \* the server changed, then the mutation's onSuccess calls invalidateQueries
                LET w1 == [Use(w) EXCEPT !.sv = @ + 1]
                IN Nothing(Invalidate([w1 EXCEPT !.invAt = w1.sv]))
           [] action = <<"event", "focus">> ->
                \* Query.onFocus, query.ts:594: the first observer that shouldFetchOnWindowFocus
                \* refetches with cancelRefetch: false
                LET w1 == Use(w)
                IN IF w1.obs.att /\ IsStale(w1.q) THEN Nothing(QFetch(w1, FALSE)) ELSE Nothing(w1)
           [] OTHER -> Nothing(w)
    [] type = "Q" ->
         CASE action = <<"setup", "opts">> ->
                \* observer.setOptions: updateResult(); the key is the same, so no fetch
                IF w.obs.gen = ctx.props.gen THEN Nothing(UpdateResult(w)) ELSE Nothing(w)
           [] action = <<"setup", "sub">> ->
                IF w.obs.gen # ctx.props.gen THEN Nothing(w)
                ELSE
                \* observer.subscribe(...): onSubscribe (queryObserver.ts:113-129), then updateResult()
                LET w1 == [w EXCEPT !.obs.sub = TRUE, !.obs.att = TRUE]            \* addObserver
                    w2 == IF ShouldFetchOnMount(w1.q)
                          THEN QFetch(w1, FALSE)                                   \* #executeFetch()
                          ELSE IF FixRetry /\ w1.r.st = "pending" THEN [UpdateResult(w1) EXCEPT !.r.rc = FALSE]
                          ELSE UpdateResult(w1)
                IN Nothing(UpdateResult(w2))
           [] action = <<"cleanup", "sub">> ->
                IF w.obs.gen # ctx.props.gen THEN Nothing(w)
                ELSE \* unsubscribe: no listeners left, destroy() -> removeObserver
                     LET w1 == [w EXCEPT !.obs.sub = FALSE]
                     IN IF w1.obs.att THEN Nothing(RemoveObserver(w1)) ELSE Nothing(w1)
           [] action = <<"cleanup", "opts">> -> Nothing(w)
           [] action = <<"event", "refetch">> ->
                \* observer.refetch(): cancelRefetch: true
                Nothing(QFetch(Use(w), TRUE))
           [] OTHER -> Nothing(w)
    [] OTHER -> Nothing(w)

\* The network and timers: the queryFn finishes, or the retry delay ends.
Changes(w) ==
    IF w.r.st # "pending" THEN {}
    ELSE IF w.r.act = "fn"
    THEN {Nothing(Succeed(w, w.r.v)), Nothing(Rejected(w))}
    ELSE {Nothing(Slept(w))}

(***************************************************************************)
(* What must hold.                                                         *)
(***************************************************************************)
Idle(w) == w.r.st = "none"

\* A query that was invalidated stays invalidated until a fetch that began
\* after the invalidation has given it data (isInvalidated is what makes
\* the next mount or refetch reload it).
InvalidationKept ==
    (Quiescent /\ Idle(world) /\ world.q.data # 0 /\ world.q.data < world.invAt) =>
        world.q.inv

\* A mounted observer does not leave an error that only the unmount's
\* cancelled retry caused.
NoLostRetry == ~world.lost

\* A fetch in the state means a retryer is running it.
NoStuckFetching ==
    Quiescent => (world.q.fs = "fetching" => world.r.st = "pending")

\* At rest, what Q shows is the query's state.
ScreenIsQuery ==
    (Quiescent /\ Idle(world)) =>
        \A s \in Instances("Screen") :
            /\ PropsOf(s).data = world.q.data
            /\ PropsOf(s).fs = world.q.fs

\* Data never goes back to an older version.
DataNeverGoesBack == world.q.data >= world.hi

Small == Bounded(3, 0)

Brief ==
    [screen |-> {<<tree[p].type, IF tree[p].type = "Screen" THEN tree[p].el.props ELSE tree[p].state>> : p \in DOMAIN tree},
     q |-> <<world.q.data, world.q.st, world.q.fs, IF world.q.inv THEN "invalidated" ELSE "valid">>,
     retryer |-> world.r,
     observer |-> <<IF world.obs.sub THEN "subscribed" ELSE "-", IF world.obs.att THEN "attached" ELSE "-">>,
     server |-> world.sv, invalidatedAt |-> world.invAt, consumed |-> world.consumed,
     rcErr |-> world.rcErr, lost |-> world.lost]
====

------------------------------ MODULE Ahooks ------------------------------
(***************************************************************************)
(* useRequest of ahooks 3.11.0: the Fetch class and the plugins loading    *)
(* delay, polling, retry, cache (staleTime), ready, with run, cancel,      *)
(* mutate, unmount, and requests that answer or fail in any order.         *)
(*                                                                         *)
(* Source: packages/hooks/src/useRequest/src of                            *)
(* https://github.com/alibaba/hooks/tree/v3.11.0                           *)
(* (a0c33c21caefda40753fe4b3cbb3b1efbabd1a79). The line numbers in the     *)
(* comments are those of that tag, in the file named in the comment. No    *)
(* code is copied; each case says what the real code does at that line.    *)
(*                                                                         *)
(*   function Req({ n, ready }) {                                          *)
(*     const r = useRequest(service, { ready, loadingDelay, pollingInterval,*)
(*                 retryCount, cacheKey, staleTime });                     *)
(*   }                                                                     *)
(*   function Parent() { {open && <Req n="A" ready={ready}/>} {HasPeer && <Req n="B"/>} } *)
(*                                                                         *)
(* A Fetch object lives in a ref, outside React: it is in the world, one   *)
(* per Req, and every setState of it re-renders the component (update()),   *)
(* so the invariants read it directly. Timers are Tasks with an id, kept in *)
(* the Fetch's fields as the plugins keep them in refs.                    *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences, FiniteSets

CONSTANTS
    UseLoadingDelay, UsePolling, UseRetry, UseCache,   \* which plugins are on
    HasPeer,         \* a second hook B on the same cacheKey
    RetryCount,      \* retryCount
    MaxEvents,       \* clicks, ready changes, publishes, mutates in all
    FixStop,         \* a run that stops because ready is false does not cancel the request in flight
    FixReturn,       \* a run answered by fresh cache runs onFinally (timers end, polling goes on)
    FixUnsub,        \* the cache plugin's unsubscribe does nothing when already unsubscribed
    FixResub         \* the cache plugin subscribes again when the effects of the hook run again

Names == IF HasPeer THEN {"A", "B"} ELSE {"A"}

Initial == [count |-> 0,        \* Fetch.count
            loading |-> TRUE, data |-> 0, err |-> FALSE,   \* Fetch.state; data 0 = undefined
            dT |-> 0, pT |-> 0, rT |-> 0,   \* timerRef.current of loadingDelay, polling, retry; 0 = none
            rc |-> 0, trig |-> FALSE,       \* retry: countRef, triggerByRetry
            ready |-> TRUE,                 \* the `ready` of the latest render
            mt |-> FALSE,                   \* mounted
            halt |-> FALSE]                 \* the user called cancel and has not run since

World == [f |-> [n \in Names |-> Initial],
          tid |-> 0,                  \* last timer id
          server |-> 1,               \* what the API serves; the request returns it as it was when sent
          cache |-> [has |-> FALSE, data |-> 0, fresh |-> FALSE],   \* utils/cache.ts, by cacheKey; fresh = within staleTime
          ls |-> <<>>,                \* utils/cacheSubscribe.ts listeners[key], in order, by hook
          n |-> 0]                    \* events used

SetF(w, n, f) == [w EXCEPT !.f[n] = f]
Done(w) == [w |-> w, tasks |-> <<>>, cancel |-> {}]
Out(r, ups) == Cancel(Result(r.w, ups, r.tasks), r.cancel)

Timer(name, n, id) == Task(name, <<n, id>>)

\* unsubscribe(): listeners[key].splice(listeners[key].indexOf(listener), 1)   (cacheSubscribe.ts:17-18)
\* indexOf is -1 when the listener is not there, and splice(-1, 1) removes the LAST one.
Unsub(ls, n) ==
    IF \E i \in DOMAIN ls : ls[i] = n
    THEN LET i == CHOOSE i \in DOMAIN ls : ls[i] = n /\ \A j \in 1..(i - 1) : ls[j] # n
         IN SubSeq(ls, 1, i - 1) \o SubSeq(ls, i + 1, Len(ls))
    ELSE IF FixUnsub \/ ls = <<>> THEN ls ELSE SubSeq(ls, 1, Len(ls) - 1)

\* cacheSubscribe.ts trigger: every listener does fetchInstance.setState({ data }).
Trigger(w, ls, v) ==
    [w EXCEPT !.f = [m \in Names |-> IF \E i \in DOMAIN ls : ls[i] = m
                                      THEN [w.f[m] EXCEPT !.data = v] ELSE w.f[m]]]

(***************************************************************************)
(* Fetch.runAsync, Fetch.ts:46-127, as far as the first await.             *)
(***************************************************************************)
Run(w, n) ==
    LET f == w.f[n]
        c == w.cache
        cc == f.count + 1                                  \* Fetch.ts:47-48
        hit == UseCache /\ c.has                           \* useCachePlugin.ts:73
        fresh == hit /\ c.fresh                            \* useCachePlugin.ts:78, staleTime
        stop == ~f.ready                                   \* useAutoRunPlugin.ts:36-38 stopNow
        armLD == UseLoadingDelay /\ ~stop                  \* useLoadingDelayPlugin.ts:24-28
        t1 == w.tid + 1
        t2 == w.tid + 2
        \* onBefore of the plugins, in useRequest.ts:46-55 order
        clr == (IF UseLoadingDelay /\ f.dT # 0 THEN {Timer("delay", n, f.dT)} ELSE {})   \* loadingDelay:19 cancelTimeout
               \cup (IF UsePolling /\ f.pT # 0 THEN {Timer("poll", n, f.pT)} ELSE {})     \* polling:34 stopPolling
               \cup (IF UseRetry /\ f.rT # 0 THEN {Timer("retry", n, f.rT)} ELSE {})      \* retry:21-23
        f1 == [f EXCEPT !.count = IF stop /\ FixStop THEN f.count ELSE cc,
                        !.rc = IF UseRetry /\ ~f.trig THEN 0 ELSE f.rc,                  \* retry:16-18
                        !.trig = IF UseRetry THEN FALSE ELSE f.trig]
    IN IF stop
       THEN [w |-> SetF(w, n, f1), tasks |-> <<>>, cancel |-> clr]     \* Fetch.ts:57-59 return, no setState
       ELSE
       LET f2 == [f1 EXCEPT !.dT = IF armLD THEN t1 ELSE f.dT,
                            !.loading = IF UseLoadingDelay \/ fresh THEN FALSE ELSE TRUE,   \* Fetch.ts:61-65 with loading: false from the plugins
                            !.data = IF hit THEN c.data ELSE f.data,
                            !.err = IF hit THEN FALSE ELSE f.err,
                            !.halt = FALSE]
           wt == [SetF(w, n, f2) EXCEPT !.tid = w.tid + 2]
           ld == IF armLD THEN <<Timer("delay", n, t1)>> ELSE <<>>
       IN IF fresh
          THEN IF FixReturn
               THEN \* the fix: onFinally runs, the delay timer is cleared and polling schedules the next run
                    [w |-> SetF(wt, n, [f2 EXCEPT !.dT = f.dT, !.pT = IF UsePolling THEN t2 ELSE f.pT]),
                     tasks |-> IF UsePolling THEN <<Timer("poll", n, t2)>> ELSE <<>>,
                     cancel |-> clr]
               ELSE [w |-> wt, tasks |-> ld, cancel |-> clr]            \* Fetch.ts:67-70 returnNow: no onFinally
          ELSE [w |-> wt,
                tasks |-> ld \o <<Task("ok", <<n, cc, w.server>>), Task("fail", <<n, cc, w.server>>)>>,
                cancel |-> clr]

(***************************************************************************)
(* The answer, Fetch.ts:84-125.                                            *)
(***************************************************************************)
Ok(w, n, cc, v) ==
    LET f == w.f[n]
        t1 == w.tid + 1
        ls1 == IF UseCache THEN Unsub(w.ls, n) ELSE w.ls                    \* useCachePlugin.ts:109
        f1 == [f EXCEPT !.data = v, !.err = FALSE, !.loading = FALSE,       \* Fetch.ts:90-94
                        !.rc = IF UseRetry THEN 0 ELSE f.rc,                \* retry:26
                        !.pT = IF UsePolling THEN t1 ELSE f.pT]             \* polling:48, in onFinally
        w1 == [SetF(w, n, f1) EXCEPT !.tid = w.tid + 1]
        w2 == IF UseCache
              THEN [Trigger([w1 EXCEPT !.cache = [has |-> TRUE, data |-> v, fresh |-> TRUE]], ls1, v)   \* useCachePlugin.ts:110-114
                    EXCEPT !.ls = ls1 \o <<n>>]                             \* useCachePlugin.ts:116
              ELSE w1
    IN IF cc # f.count THEN Done(w)                                         \* Fetch.ts:84-86 CancelledError
       ELSE [w |-> w2,
             tasks |-> IF UsePolling THEN <<Timer("poll", n, t1)>> ELSE <<>>,
             cancel |-> {Task("fail", <<n, cc, v>>)} \cup
                        (IF UseLoadingDelay /\ f.dT # 0 THEN {Timer("delay", n, f.dT)} ELSE {})]   \* loadingDelay:37 onFinally

Fail(w, n, cc, v) ==
    LET f == w.f[n]
        t1 == w.tid + 1
        t2 == w.tid + 2
        rc1 == f.rc + 1                                                    \* retry:29
        retry == UseRetry /\ rc1 <= RetryCount                             \* retry:30
        f1 == [f EXCEPT !.err = TRUE, !.loading = FALSE,                   \* Fetch.ts:111-114
                        !.rc = IF ~UseRetry THEN f.rc ELSE IF retry THEN rc1 ELSE 0,   \* retry:38
                        !.rT = IF retry THEN t1 ELSE f.rT,
                        !.pT = IF UsePolling THEN t2 ELSE f.pT]
    IN IF cc # f.count THEN Done(w)                                        \* Fetch.ts:107-109
       ELSE [w |-> [SetF(w, n, f1) EXCEPT !.tid = w.tid + 2],
             tasks |-> (IF retry THEN <<Timer("retry", n, t1)>> ELSE <<>>) \o     \* retry:33-36 setTimeout(refresh)
                       (IF UsePolling THEN <<Timer("poll", n, t2)>> ELSE <<>>),   \* polling:48 in onFinally
             cancel |-> {Task("ok", <<n, cc, v>>)} \cup
                        (IF UseLoadingDelay /\ f.dT # 0 THEN {Timer("delay", n, f.dT)} ELSE {})]

\* Fetch.cancel, Fetch.ts:142-149. The unmount runs it too (useRequestImplement.ts:58-60).
CancelOp(w, n) ==
    LET f == w.f[n]
        f1 == [f EXCEPT !.count = @ + 1, !.loading = FALSE,
                        !.rc = IF UseRetry THEN 0 ELSE f.rc]               \* retry:42
    IN [w |-> SetF(w, n, f1), tasks |-> <<>>,
        cancel |-> (IF UseLoadingDelay /\ f.dT # 0 THEN {Timer("delay", n, f.dT)} ELSE {})   \* loadingDelay:40
                   \cup (IF UsePolling /\ f.pT # 0 THEN {Timer("poll", n, f.pT)} ELSE {})     \* polling:63
                   \cup (IF UseRetry /\ f.rT # 0 THEN {Timer("retry", n, f.rT)} ELSE {})]     \* retry:43-45

\* Fetch.mutate, Fetch.ts:161-167.
MutateOp(w, n, v) ==
    LET ls1 == IF UseCache THEN Unsub(w.ls, n) ELSE w.ls                    \* useCachePlugin.ts:124
        w1 == IF UseCache
              THEN [Trigger([w EXCEPT !.cache = [has |-> TRUE, data |-> v, fresh |-> TRUE]], ls1, v)
                    EXCEPT !.ls = ls1 \o <<n>>]                             \* useCachePlugin.ts:125-132
              ELSE w
    IN Done([w1 EXCEPT !.f[n].data = v])

(***************************************************************************)
(* The components.                                                         *)
(***************************************************************************)
Hooks(type, props) ==
    IF type = "Parent" THEN [open |-> TRUE, ready |-> TRUE] ELSE [none |-> 0]

App == Element("Parent", NoProps)

View(type, props, state, w) ==
    IF type = "Parent"
    THEN Output((IF state.open THEN <<Element("Req", [n |-> "A", ready |-> state.ready])>> ELSE <<Hole>>) \o
                (IF HasPeer THEN <<Element("Req", [n |-> "B", ready |-> TRUE])>> ELSE <<>>),
                <<>>,
                {"ready", "close", "publish", "age", "expire"} \cup (IF state.open THEN {} ELSE {"late"}))
    ELSE Output(<<>>,
                <<LayoutEffect("sub", <<>>),             \* useCreation in the render: subscribe to the cache
                  EveryRender(LayoutEffect("opt", <<>>)),   \* fetchInstance.pluginImpls = plugins.map(...) in the render
                  PassiveEffect("rst", <<>>),            \* createUpdateEffect, the isMounted reset
                  PassiveEffect("rdy", <<props.ready>>), \* useUpdateEffect(..., [ready])
                  PassiveEffect("life", <<>>)>>,         \* useMount, useUnmount
                {"run", "cancel", "mutate"})

Act(type, action, ctx, w) ==
  IF action[1] = "event" /\ w.n >= MaxEvents THEN Nothing(w)
  \* A click cannot come before the mount effects of the page ran, or after the hook is gone.
  ELSE IF action[1] = "event" /\ type = "Parent" /\ ctx.state.open /\ ~w.f["A"].mt THEN Nothing(w)
  ELSE IF action[1] = "event" /\ type = "Req" /\ ~w.f[ctx.props.n].mt THEN Nothing(w)
  ELSE
  LET Use == [w EXCEPT !.n = @ + 1] IN
  CASE type = "Parent" ->
         CASE action = <<"event", "ready">> ->
                Result(Use, <<Set(ctx.self, "ready", ~ctx.state.ready)>>, <<>>)
           [] action = <<"event", "close">> ->
                Result(Use, <<Set(ctx.self, "open", FALSE)>>, <<>>)
           [] action = <<"event", "publish">> -> Nothing([Use EXCEPT !.server = @ + 1])
           [] action = <<"event", "age">> -> Nothing([Use EXCEPT !.cache.fresh = FALSE])      \* staleTime passes
           [] action = <<"event", "expire">> ->                                                \* cacheTime passes: cache.ts:29-31
                Nothing([Use EXCEPT !.cache = [has |-> FALSE, data |-> 0, fresh |-> FALSE]])
           [] action = <<"event", "late">> ->                                                  \* mutate of the unmounted A, kept in a closure
                Nothing(MutateOp(Use, "A", 100).w)
           [] OTHER -> Nothing(w)
    [] type = "Req" ->
         LET n == ctx.props.n
             f == w.f[n]
         IN CASE action = <<"setup", "sub">> ->
                  IF ReadRef(ctx, "s", FALSE) \/ ~UseCache THEN Nothing(w)
                  ELSE Result([w EXCEPT !.ls = @ \o <<n>>], <<SetRef(ctx.self, "s", TRUE)>>, <<>>)   \* useCachePlugin.ts:56
            [] action = <<"setup", "opt">> ->
                  Nothing(SetF(w, n, [f EXCEPT !.ready = ctx.props.ready]))
            [] action = <<"setup", "rdy">> ->
                  IF ~ReadRef(ctx, "m", FALSE) THEN Result(w, <<SetRef(ctx.self, "m", TRUE)>>, <<>>)
                  ELSE IF ctx.props.ready THEN Out(Run(w, n), <<>>)          \* useAutoRunPlugin.ts:13-18
                  ELSE Nothing(w)
            [] action = <<"cleanup", "rst">> -> Result(w, <<SetRef(ctx.self, "m", FALSE)>>, <<>>)
            [] action = <<"setup", "life">> ->
                  LET w0 == IF FixResub /\ UseCache /\ ~(\E i \in DOMAIN w.ls : w.ls[i] = n)
                            THEN [w EXCEPT !.ls = @ \o <<n>>] ELSE w
                      w1 == SetF(w0, n, [f EXCEPT !.mt = TRUE])
                  IN IF ctx.props.ready THEN Out(Run(w1, n), <<>>) ELSE Nothing(w1)   \* useRequestImplement.ts:49-55
            [] action = <<"cleanup", "life">> ->
                  LET w1 == [SetF(w, n, [f EXCEPT !.mt = FALSE]) EXCEPT !.ls = IF UseCache THEN Unsub(w.ls, n) ELSE w.ls]   \* useCachePlugin.ts:61-63
                  IN Out(CancelOp(w1, n), <<>>)
            [] action = <<"event", "run">> -> Out(Run(Use, n), <<>>)
            [] action = <<"event", "cancel">> ->
                  Out(CancelOp(SetF(Use, n, [f EXCEPT !.halt = TRUE]), n), <<>>)
            [] action = <<"event", "mutate">> -> Nothing(MutateOp(Use, n, 100).w)
            [] action[1] = "task" /\ action[2] = "ok" -> Out(Ok(w, n, action[3][2], action[3][3]), <<>>)
            [] action[1] = "task" /\ action[2] = "fail" -> Out(Fail(w, n, action[3][2], action[3][3]), <<>>)
            [] action[1] = "task" /\ action[2] = "delay" ->                    \* useLoadingDelayPlugin.ts:26-28
                  Nothing(SetF(w, n, [f EXCEPT !.loading = TRUE]))
            [] action[1] = "task" /\ action[2] = "poll" -> Out(Run(w, n), <<>>)    \* usePollingPlugin.ts:55 refresh()
            [] action[1] = "task" /\ action[2] = "retry" ->                          \* useRetryPlugin.ts:34-35
                  Out(Run(SetF(w, n, [f EXCEPT !.trig = TRUE]), n), <<>>)
            [] OTHER -> Nothing(w)
    [] OTHER -> Nothing(w)

(***************************************************************************)
(* What must hold. Each is checked when React is idle and, for a hook, when *)
(* none of its requests or loading-delay timers is in flight.              *)
(***************************************************************************)
Pending(n, names) == \E i \in DOMAIN tasks : tasks[i].arg[1] = n /\ tasks[i].name \in names
Busy(n) == Pending(n, {"ok", "fail", "delay"})

\* No spinner without a request: `loading` is false when the hook has nothing in flight.
NoStuckLoading == Quiescent => \A n \in Names : world.f[n].mt /\ ~Busy(n) => ~world.f[n].loading

\* Polling goes on: a mounted, ready hook that the user has not cancelled
\* always has a request or a timer that leads to the next request.
PollingAlive ==
    Quiescent /\ UsePolling => \A n \in Names :
        world.f[n].mt /\ world.f[n].ready /\ ~world.f[n].halt =>
            Pending(n, {"ok", "fail", "poll", "retry"})

\* No timer outlives the hook: nothing of an unmounted hook runs later.
NoTimerAfterUnmount ==
    Quiescent => \A i \in DOMAIN tasks :
        tasks[i].name \in {"poll", "retry", "delay"} => world.f[tasks[i].arg[1]].mt

\* A mounted hook on a cacheKey is subscribed to it when it has nothing in flight.
Subscribed ==
    Quiescent /\ UseCache => \A n \in Names :
        world.f[n].mt /\ ~Busy(n) => \E i \in DOMAIN world.ls : world.ls[i] = n

Small == Bounded(4, 8) /\ world.tid <= 10

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [i \in DOMAIN tasks |-> <<tasks[i].name, tasks[i].arg>>],
     world |-> world]
=============================================================================

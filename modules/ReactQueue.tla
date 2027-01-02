----------------------------- MODULE ReactQueue -----------------------------
(***************************************************************************)
(* The queue of state updates of one instance, with priorities.            *)
(*                                                                         *)
(* A render processes the updates of the lanes it renders, in the order    *)
(* they were made. Once it skips one, that update and every later one stay *)
(* queued, on top of the state before the skipped one, and are applied     *)
(* again by the later render. So the final state is the one every update   *)
(* gives in order, whatever was rendered first.                            *)
(***************************************************************************)
EXTENDS Integers, Sequences

CONSTANT Apply(_, _, _)

\* "$force" only makes the component render: an external store changed.
\* "$optimistic" is kept by the render, not the state.
ApplyUpdateWith(state, u, world) ==
    IF u.fn \in {"$force", "$optimistic"} THEN state
    ELSE [state EXCEPT ![u.hook] =
              IF u.fn = "set" THEN u.arg
              ELSE Apply(u.fn, @,
                         IF "readsWorld" \in DOMAIN u
                         THEN [arg |-> u.arg, world |-> world]
                         ELSE u.arg)]

ApplyUpdate(state, u) == ApplyUpdateWith(state, u, 0)

(* A queued update is an update with a lane: "sync", "default",           *)
(* "transition", or "done" for one that an earlier render applied.        *)
RECURSIVE Fold(_, _, _, _)
Fold(acc, q, lanes, world) ==
    IF q = <<>> THEN acc
    ELSE LET u == Head(q)
             in == u.lane \in lanes \cup {"done"}
             skip == ~in
             keep == skip \/ acc.queue # <<>>
         IN Fold([state |-> IF in THEN ApplyUpdateWith(acc.state, u, world) ELSE acc.state,
                  base |-> IF skip /\ acc.queue = <<>> THEN acc.state ELSE acc.base,
                  queue |-> IF ~keep THEN acc.queue
                            ELSE Append(acc.queue,
                                        IF in THEN [u EXCEPT !.lane = "done"] ELSE u),
                  processed |-> acc.processed \/ u.lane \in lanes,
                  callbacks |-> IF u.lane \in lanes /\ "callback" \in DOMAIN u
                                THEN Append(acc.callbacks, u.callback)
                                ELSE acc.callbacks],
                 Tail(q), lanes, world)

\* The state a render of `lanes` shows, and what stays queued for later.
ProcessWith(base, q, lanes, world) ==
    LET acc == Fold([state |-> base, base |-> base, queue |-> <<>>,
                     processed |-> FALSE, callbacks |-> <<>>], q, lanes, world)
    IN [acc EXCEPT !.base = IF acc.queue = <<>> THEN acc.state ELSE @]

Process(base, q, lanes) == ProcessWith(base, q, lanes, 0)

\* Per-hook queues for a function component: skipping an update on one hook
\* leaves every other hook's baseState free to advance.
RECURSIVE FoldHooks(_, _, _, _)
FoldHooks(acc, q, lanes, world) ==
    IF q = <<>> THEN acc
    ELSE LET u == Head(q)
             in == u.lane \in lanes \cup {"done"}
             skip == ~in
             h == u.hook
             real == h \in DOMAIN acc.base
             firstSkip == skip /\ real /\ h \notin acc.skipped
             keep == skip \/ (real /\ h \in acc.skipped)
             nextState == IF in THEN ApplyUpdateWith(acc.state, u, world) ELSE acc.state
         IN FoldHooks(
                [state |-> nextState,
                 base |-> IF firstSkip THEN [acc.base EXCEPT ![h] = acc.state[h]]
                          ELSE acc.base,
                 skipped |-> IF firstSkip THEN acc.skipped \cup {h} ELSE acc.skipped,
                 queue |-> IF ~keep THEN acc.queue
                           ELSE Append(acc.queue,
                                       IF in THEN [u EXCEPT !.lane = "done"] ELSE u),
                 processed |-> acc.processed \/ u.lane \in lanes,
                 callbacks |-> IF u.lane \in lanes /\ "callback" \in DOMAIN u
                               THEN Append(acc.callbacks, u.callback)
                               ELSE acc.callbacks],
                Tail(q), lanes, world)

ProcessHooks(base, q, lanes, world) ==
    LET acc == FoldHooks([state |-> base, base |-> base, skipped |-> {},
                          queue |-> <<>>, processed |-> FALSE, callbacks |-> <<>>],
                         q, lanes, world)
    IN [acc EXCEPT !.base = [h \in DOMAIN base |->
                                IF h \in acc.skipped THEN acc.base[h] ELSE acc.state[h]]]
=============================================================================

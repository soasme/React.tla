--------------------------- MODULE ReactQueueTest ---------------------------
(***************************************************************************)
(* The update queue's promise: whatever lanes render first, once all have  *)
(* rendered the state is that of every update applied in the order made.   *)
(***************************************************************************)
EXTENDS Integers, Sequences

Apply(fn, value, arg) == IF fn = "add" THEN value + arg ELSE value * arg

INSTANCE ReactQueue

Lanes == {"sync", "default", "transition"}

Updates ==
    [hook : {"n"}, fn : {"set", "add", "mul"}, arg : {2, 3}, lane : Lanes]

Queues == UNION {[1..n -> Updates] : n \in 0..3}

RECURSIVE InOrder(_, _)
InOrder(state, q) ==
    IF q = <<>> THEN state ELSE InOrder(ApplyUpdate(state, Head(q)), Tail(q))

Render(q, lanes) == Process([n |-> 1], q, lanes)

\* Render some lanes, then all of them: what is left gives the same state.
ASSUME \A q \in Queues : \A first \in SUBSET Lanes :
         LET one == Render(q, first)
             two == Process(one.base, one.queue, Lanes)
         IN /\ two.state = InOrder([n |-> 1], q)
            /\ two.queue = <<>>

\* A render of every lane at once leaves nothing queued.
ASSUME \A q \in Queues : Render(q, Lanes).queue = <<>>
=============================================================================

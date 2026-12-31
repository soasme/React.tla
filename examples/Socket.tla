------------------------------- MODULE Socket -------------------------------
(***************************************************************************)
(* A counter that sends each new value over a socket and shows the echo:   *)
(*                                                                         *)
(*   socket.onmessage = (e) => setEchoed(e.data);                          *)
(*   const send = () => { setN(n + 1); socket.send(n + 1); };              *)
(*                                                                         *)
(* A socket delivers in order, so the last echo is the last value sent.    *)
(* With requests of their own instead (Ordered = FALSE) it need not be.    *)
(***************************************************************************)
EXTENDS React

CONSTANT Ordered

App == Element("Counter", NoProps)
World == [none |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF state.n < 3 THEN {"send"} ELSE {})

Hooks(type, props) == [n |-> 0, echoed |-> 0]

Echo(n) == IF Ordered THEN InOrder(Task("echo", n)) ELSE Task("echo", n)

Act(type, action, ctx, w) ==
    CASE action = <<"event", "send">> ->
           Result(w, <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<Echo(ctx.state.n + 1)>>)
      [] action[1] = "task" ->
           Result(w, <<Set(ctx.self, "echoed", action[3])>>, <<>>)

ShowsLastSent ==
    (Quiescent /\ tasks = <<>>) =>
        \A p \in Instances("Counter") : StateOf(p).echoed = StateOf(p).n
=============================================================================

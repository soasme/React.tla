----------------------------- MODULE InstanceId -----------------------------
(***************************************************************************)
(* A field of the world and one of the state hold no instance at first and *)
(* an instance id later. TLC compares only values of one kind, and         *)
(* NoInstance is of the kind of ctx.self (issue #129).                     *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [ap |-> NoInstance]

View(type, props, state, w) == Output(<<>>, <<>>, {"take", "drop"})

Hooks(type, props) == [owner |-> NoInstance]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "take">> ->
           Result([w EXCEPT !.ap = ctx.self],
                  <<Set(ctx.self, "owner", ctx.self)>>, <<>>)
      [] action = <<"event", "drop">> ->
           Result([w EXCEPT !.ap = NoInstance],
                  <<Set(ctx.self, "owner", NoInstance),
                    \* To no instance: dropped.
                    Set(NoInstance, "owner", ctx.self)>>, <<>>)

SameOwner ==
    Quiescent => \A p \in Instances("App") : StateOf(p).owner = world.ap
=============================================================================

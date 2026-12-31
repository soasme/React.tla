----------------------------- MODULE Microtasks -----------------------------
(***************************************************************************)
(* Microtasks run in the order queued, also one that a microtask queues,   *)
(* before every task, event and Env result (issue #117).                   *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [ran |-> <<>>, queued |-> FALSE, between |-> FALSE, passive |-> FALSE,
          after |-> FALSE, clicks |-> 0]

View(type, props, state, w) ==
    Output(<<>>, <<>>, IF w.clicks < 2 THEN {"go"} ELSE {})

Hooks(type, props) == [n |-> 0]

\* Something other than a microtask runs.
Other(w) == [w EXCEPT !.between = @ \/ w.queued]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "go">> ->
           Result([Other(w) EXCEPT !.queued = TRUE, !.clicks = @ + 1, !.ran = <<>>],
                  <<Set(ctx.self, "n", ctx.state.n + 1)>>,
                  <<Task("task", 0), Microtask("first", 0), Microtask("second", 0)>>)
      [] action = <<"task", "first", 0>> ->
           Result([w EXCEPT !.ran = Append(@, "first")], <<>>, <<Microtask("third", 0)>>)
      [] action = <<"task", "second", 0>> ->
           Nothing([w EXCEPT !.ran = Append(@, "second")])
      [] action = <<"task", "third", 0>> ->
           Nothing([w EXCEPT !.ran = Append(@, "third"), !.queued = FALSE])
      [] action = <<"task", "task", 0>> -> Nothing(Other(w))

Outside(w) == IF w.clicks = 1 /\ ~w.after THEN {Nothing([Other(w) EXCEPT !.after = TRUE])}
              ELSE {}

InOrder3 ==
    \A i \in DOMAIN world.ran : world.ran[i] = <<"first", "second", "third">>[i]
NothingBetween == ~world.between
AllRun == Quiescent /\ world.clicks > 0 => Len(world.ran) = 3
=============================================================================

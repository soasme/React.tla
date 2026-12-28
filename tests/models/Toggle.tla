------------------------------- MODULE Toggle -------------------------------
(***************************************************************************)
(* A child that is mounted and unmounted for ever. Bounded makes it        *)
(* finite. Its effect's cleanup runs exactly as often as its setup.       *)
(***************************************************************************)
EXTENDS React, FiniteSets

App == Element("App", NoProps)
World == [live |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.open THEN Element("Child", NoProps) ELSE Hole>>, <<>>, {"toggle"})
    ELSE Output(<<>>, <<PassiveEffect("count", <<>>)>>, {})

Hooks(type, props) == IF type = "App" THEN [open |-> FALSE] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           Result(w, <<Set(ctx.self, "open", ~ctx.state.open)>>, <<>>)
      [] action = <<"setup", "count">> -> Nothing([w EXCEPT !.live = @ + 1])
      [] action = <<"cleanup", "count">> -> Nothing([w EXCEPT !.live = @ - 1])

OneSubscriptionPerChild == Quiescent => world.live = Cardinality(Instances("Child"))

Small == Bounded(3, 0)
=============================================================================

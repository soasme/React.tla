---------------------------- MODULE RefOfRemount ----------------------------
\* RefOf reads the instance mounted at a path now: after a remount the ref is
\* at its initial value again, and it is 1 only in the instance that wrote it.
EXTENDS React

App == Element("App", NoProps)
World == [wrote |-> 0]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<IF state.show THEN Element("Child", NoProps) ELSE Hole>>, <<>>, {"toggle"})
    ELSE Output(<<>>, <<>>, {"mark"})

Hooks(type, props) == IF type = "App" THEN [show |-> TRUE] ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "toggle">> ->
           Result(w, <<Set(ctx.self, "show", ~ctx.state.show)>>, <<>>)
      [] action = <<"event", "mark">> ->
           Result([w EXCEPT !.wrote = ctx.self.gen], <<SetRef(ctx.self, "n", 1)>>, <<>>)
      [] OTHER -> Nothing(w)

OwnRef ==
    \A p \in Instances("Child") : (RefOf(p, "n", 0) = 1) <=> (world.wrote = tree[p].gen)
Short == Bounded(3, 0)
=============================================================================

----------------------------- MODULE RenderReads -----------------------------
\* A render reads a ref, and a memo depends on it. The render's effects, and
\* what they started, keep the value, while ReadRef gives the live one. After
\* downshift's useIsInitialMount, without the cleanup that writes TRUE again:
\*   useEffect(() => { ref.current = false }, []); return ref.current
EXTENDS React

App == Element("App", NoProps)
World == [seen |-> {}]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("mount", <<>>), PassiveEffect("status", <<state.open>>),
             PassiveEffect("once", <<>>)>>,
           IF state.open THEN {} ELSE {"toggle"})

Hooks(type, props) ==
    WithReads(WithHooks([open |-> FALSE], <<UseMemo("label", <<"first">>)>>),
              [first |-> TRUE])

Label(name, state, props) == IF state.first THEN "mount" ELSE "update"

\* What ran, the value its closure has, the live value, and state.open then.
Seen(ctx, w, who) ==
    [w EXCEPT !.seen = @ \cup {<<who, ctx.state.first, ctx.state.label,
                                  ReadRef(ctx, "first", TRUE),
                                  ctx.state.open>>}]

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "mount">> ->
           Result(w, <<SetRef(ctx.self, "first", FALSE)>>, <<>>)
      [] action = <<"setup", "status">> -> Nothing(Seen(ctx, w, "status"))
      [] action = <<"setup", "once">> -> Result(w, <<>>, <<Task("later", 0)>>)
      [] action[1] = "task" -> Nothing(Seen(ctx, w, "task"))
      [] action = <<"event", "toggle">> ->
           Result(w, <<Set(ctx.self, "open", TRUE)>>, <<>>)
      [] OTHER -> Nothing(w)

\* The mount's status effect runs after "mount" wrote the ref, with the value
\* of its render; the one of a later render has the new value. The task keeps
\* the mount's closure, whenever it finishes.
Closures ==
    world.seen \subseteq {<<"status", TRUE, "mount", FALSE, FALSE>>,
                          <<"status", FALSE, "update", FALSE, TRUE>>,
                          <<"task", TRUE, "mount", FALSE, FALSE>>}

Short == Bounded(1, 4)
=============================================================================

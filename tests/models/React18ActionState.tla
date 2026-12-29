---------------------------- MODULE React18ActionState ----------------------------
\* useActionState on React 18: the check must fail.
EXTENDS React

App == Element("App", NoProps)
World == [none |-> 0]
View(type, props, state, w) == Output(<<>>, <<PassiveEffect("go", <<>>)>>, {})
Hooks(type, props) == [n |-> 0, busy |-> FALSE]
Act(type, action, ctx, w) == Result(w, <<DispatchAction(ctx.self, "n", "busy", 1)>>, <<>>)
=============================================================================

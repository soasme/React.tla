-------------------------- MODULE HostSwitchRefKind --------------------------
\* Switching an unkeyed Host between a ref callback and a ref object fails.
EXTENDS React

App == Element("App", NoProps)
World == 0
View(type, props, state, w) ==
    Output(<<Host(IF state.obj THEN RefObject("el") ELSE RefCallback("el", <<>>), <<>>)>>,
           <<>>, {"swap"})
Hooks(type, props) == [obj |-> FALSE]
Act(type, action, ctx, w) ==
    IF action = <<"event", "swap">>
    THEN Result(w, <<Set(ctx.self, "obj", ~ctx.state.obj)>>, <<>>)
    ELSE Nothing(w)
=============================================================================

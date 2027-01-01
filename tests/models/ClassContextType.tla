--------------------------- MODULE ClassContextType ----------------------------
(***************************************************************************)
(* Class component static contextType via WithContext (#67):               *)
(* - DefaultChild (no Provider above) reads the default in Render and Do.  *)
(* - MemoChild (wrapped in Memo) re-renders when Provider changes, without *)
(*   changing props, reads state.context in Render, and a live Task sees   *)
(*   the updated ctx.context after commit.                                 *)
(* - SkipChild returns FALSE from shouldComponentUpdate, yet still updates *)
(*   on a context change (matching React 18 and 19).                       *)
(* - DerivedChild has getDerivedStateFromProps returning a clean state     *)
(*   record without "context".                                             *)
(***************************************************************************)
EXTENDS React

App == Element("App", NoProps)
World == [defaultCtx |-> "none", defaultRender |-> "none",
          memoCtx |-> "none", skipCtx |-> "none", derivedCtx |-> "none",
          derivedCount |-> 0, taskStarted |-> FALSE, taskCtx |-> "none",
          switchedBeforeTask |-> FALSE, propsChanged |-> FALSE]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<Element("DefaultChild", NoProps),
                    Provider("Theme", state.theme,
                             <<Memo(Element("MemoChild", [p |-> 1])),
                               Memo(Element("SkipChild", NoProps)),
                               Memo(Element("DerivedChild", NoProps))>>)>>,
                  <<>>,
                  IF ~state.switched THEN {"switch"} ELSE {})
      [] type = "MemoChild" ->
           Output(<<Text(state.context)>>, <<>>, {})
      [] type = "DefaultChild" ->
           Output(<<Text(state.context)>>, <<>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [theme |-> "a", switched |-> FALSE]
      [] type = "DefaultChild" ->
           WithContext(ClassState([x |-> 0], {"componentDidMount"}), "Theme", "default")
      [] type = "MemoChild" ->
           WithContext(ClassState([x |-> 0], {"componentDidMount", "componentDidUpdate"}),
                       "Theme", "default")
      [] type = "SkipChild" ->
           WithContext(ClassState([n |-> 0], {"shouldComponentUpdate", "componentDidUpdate"}),
                       "Theme", "default")
      [] type = "DerivedChild" ->
           ClassState(WithContext([d |-> 0], "Theme", "default"),
                      {"getDerivedStateFromProps", "componentDidUpdate"})

Updaters(fn, value, arg) ==
    CASE fn = "shouldComponentUpdate" -> FALSE
      [] fn = "getDerivedStateFromProps" -> [d |-> value.d + 1]
      [] OTHER -> value

Act(type, action, ctx, w) ==
    CASE type = "App" /\ action = <<"event", "switch">> ->
           Result(w, <<Set(ctx.self, "theme", "b"),
                       Set(ctx.self, "switched", TRUE)>>, <<>>)
      [] type = "DefaultChild" /\ action = <<"componentDidMount">> ->
           Nothing([w EXCEPT !.defaultCtx = ctx.context])
      [] type = "MemoChild" /\ action = <<"componentDidMount">> ->
           IF ~w.taskStarted
           THEN Result([w EXCEPT !.memoCtx = ctx.context, !.taskStarted = TRUE],
                       <<>>, <<Task("later", 0)>>)
           ELSE Nothing([w EXCEPT !.memoCtx = ctx.context])
      [] type = "MemoChild" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.memoCtx = ctx.context,
                             !.propsChanged = @ \/ action[2] # ctx.props])
      [] type = "MemoChild" /\ action = <<"task", "later", 0>> ->
           Nothing([w EXCEPT !.taskCtx = ctx.context,
                             !.switchedBeforeTask = (w.memoCtx = "b")])
      [] type = "SkipChild" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.skipCtx = ctx.context])
      [] type = "DerivedChild" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.derivedCtx = ctx.context,
                             !.derivedCount = @ + 1])
      [] OTHER -> Nothing(w)

PropsNeverChanged == ~world.propsChanged

DefaultSeen ==
    Quiescent => world.defaultCtx = "default"

ContextDelivered ==
    (Quiescent /\ tasks = <<>> /\ \E a \in Instances("App") : StateOf(a).switched) =>
        /\ world.memoCtx = "b"
        /\ world.skipCtx = "b"
        /\ world.derivedCtx = "b"
        /\ world.derivedCount >= 1
        /\ \A t \in Instances("$text") :
              PropsOf(t).value \in {"default", "b"}

LiveTaskSeesNewContext ==
    world.switchedBeforeTask => world.taskCtx = "b"
=============================================================================

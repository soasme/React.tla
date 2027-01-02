-------------------------- MODULE RenderSetState ----------------------------
(***************************************************************************)
(* Tests Rerender with Set, Update, Reduce, WithWorld, UseSelf, Hydrate,   *)
(* and the RE_RENDER_LIMIT of 25 re-renders (caught by an error boundary). *)
(***************************************************************************)
EXTENDS React

CONSTANT Limit

App == IF Limit <= 25
       THEN Hydrate([tag |-> 7], Element("Boundary", NoProps))
       ELSE Element("Boundary", NoProps)
World == [tag |-> 7]

View(type, props, state, w) ==
    CASE type = "Boundary" ->
           IF state.err = 1
           THEN Output(<<Text("caught")>>, <<>>, {})
           ELSE Output(<<Element("Counter", NoProps)>>, <<>>, {})
      [] type = "Counter" ->
           IF state.n < Limit
           THEN IF state.n = 0
                THEN Rerender(<<Set(state.me, "n", 1)>>)
                ELSE IF state.n = 1
                THEN Rerender(<<Update(Self, "n", "add", 1)>>)
                ELSE IF state.n = 2
                THEN Rerender(<<Reduce(Self, "n", "add", 1)>>)
                ELSE IF state.n = 3
                THEN Rerender(<<WithWorld(Update(Self, "n", "bumpWorld", 1))>>)
                ELSE Rerender(<<Update(Self, "n", "add", 1)>>)
           ELSE Output(<<Text(state.n)>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "Boundary" ->
           ClassState([err |-> 0], {"getDerivedStateFromError"})
      [] type = "Counter" ->
           WithHooks([n |-> 0], <<UseSelf("me")>>)

Updaters(fn, value, arg) ==
    CASE fn = "add" -> value + arg
      [] fn = "bumpWorld" -> IF arg.world.tag = 7 THEN value + arg.arg ELSE value
      [] fn = "getDerivedStateFromError" -> [value EXCEPT !.err = 1]

Act(type, action, ctx, w) == Nothing(w)

Expected ==
    Quiescent =>
        IF Limit <= 25
        THEN \E p \in Instances("Counter") : StateOf(p).n = Limit
        ELSE \E p \in Instances("Boundary") : StateOf(p).err = 1
=============================================================================

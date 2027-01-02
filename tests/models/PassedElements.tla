------------------------- MODULE PassedElements -------------------------
(***************************************************************************)
(* An element that a component gets as a prop and renders is the object    *)
(* its owner made. When the wrapper updates on its own, React renders it    *)
(* again with the same element and bails out: the component below does not *)
(* render, componentDidUpdate does not run, and an effect that depends on a *)
(* prop of it does not run again. When the owner renders, the element is    *)
(* new, and a prop that is a literal (FreshProps) is a change. The same    *)
(* holds when the element goes through two wrappers. React 18.3.1 and       *)
(* 19.3.1 do all of this.                                                   *)
(***************************************************************************)
EXTENDS React

\* k1 and k2: a literal prop. k3: none. The owner writes each element once.
Kid(name, type, t) == KeyedElement(type, name, t)
C(name) == Kid(name, "C", FreshProps({"t"}, [name |-> name]))
App == Element("App", NoProps)
Counts == [k1 |-> 0, k2 |-> 0, k3 |-> 0]
World == [du |-> Counts, upd |-> Counts, fx |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<KeyedElement("W", "w1", [kid |-> C("k1")]),
                    KeyedElement("V", "v", [kid |-> C("k2")]),
                    KeyedElement("W", "w3", [kid |-> Kid("k3", "C", [name |-> "k3", t |-> 0])]),
                    KeyedElement("W", "w4", [kid |-> Kid("f", "F", FreshProps({"t"}, [name |-> "f"]))])>>,
                  <<>>, IF state.n < 2 THEN {"bump"} ELSE {})
      [] type = "W" -> Output(<<props.kid>>, <<>>, IF state.n < 1 THEN {"bump"} ELSE {})
      \* Two wrappers: V hands the element on to W.
      [] type = "V" -> Output(<<KeyedElement("W", "w2", [kid |-> props.kid])>>, <<>>,
                              IF state.n < 1 THEN {"bump"} ELSE {})
      [] type = "F" -> Output(<<>>, <<PassiveEffect("f", <<props.t>>)>>, {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "C" -> ClassState([k |-> 0], {"componentDidUpdate"})
      [] OTHER -> [n |-> 0]

Act(type, action, ctx, w) ==
    CASE action = <<"event", "bump">> -> Result(w, <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<>>)
      [] type = "C" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.upd[ctx.props.name] = @ + 1,
                             !.du[ctx.props.name] = @ + IF action[2].t # ctx.props.t THEN 1 ELSE 0])
      [] type = "F" /\ action = <<"setup", "f">> -> Nothing([w EXCEPT !.fx = @ + 1])
      [] OTHER -> Nothing(w)

Updaters(fn, value, arg) == value

\* With n renders of the owner after the mount, and any bump of a wrapper.
Passed ==
    Quiescent => \A a \in Instances("App") :
        LET n == StateOf(a).n
        IN /\ world.du = [k1 |-> n, k2 |-> n, k3 |-> 0]
           /\ world.upd = [k1 |-> n, k2 |-> n, k3 |-> n]
           /\ world.fx = 1 + n
=============================================================================

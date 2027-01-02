--------------------------- MODULE PropIdentity ---------------------------
(***************************************************************************)
(* A prop written as a literal in JSX (`t={[0, 1]}`) is new in every render *)
(* of the owner. A class that compares it with !== in componentDidUpdate   *)
(* sees a change after every render of the owner, and not after a render   *)
(* of its own. So does shouldComponentUpdate, and React.memo renders it.   *)
(* A prop that is a constant is never a change. React 18.3.1 and 19.3.1    *)
(* do all of this.                                                         *)
(*                                                                         *)
(* Literal = FALSE writes the prop by value, which is what `=` sees if the *)
(* model has no FreshProps: all of the changes are gone.                        *)
(***************************************************************************)
EXTENDS React

CONSTANT Literal

\* a: a prop that is a literal. b: a prop that is a constant.
Prop(name) == IF Literal /\ name = "a" THEN FreshProps({"t"}, [name |-> name]) ELSE [name |-> name, t |-> 0]

App == Element("App", NoProps)
Counts == [a |-> 0, b |-> 0]
World == [du |-> Counts, upd |-> Counts, m |-> Counts, p |-> Counts]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(<<KeyedElement("C", "Ca", Prop("a")), KeyedElement("C", "Cb", Prop("b")),
                    Memo(KeyedElement("M", "Ma", Prop("a"))), Memo(KeyedElement("M", "Mb", Prop("b"))),
                    KeyedElement("P", "Pa", Prop("a")), KeyedElement("P", "Pb", Prop("b"))>>,
                  <<>>, IF state.n < 2 THEN {"bump"} ELSE {})
      [] type = "M" -> Output(<<>>, <<EveryRender(LayoutEffect("m", <<>>))>>, {})
      [] type = "C" -> Output(<<>>, <<>>, IF state.k = 0 /\ props.name = "a" THEN {"poke"} ELSE {})
      [] OTHER -> Output(<<>>, <<>>, {})

Hooks(type, props) ==
    CASE type = "App" -> [n |-> 0]
      [] type = "C" -> ClassState([k |-> 0], {"componentDidUpdate"})
      [] type = "P" -> ClassState([k |-> 0], {"shouldComponentUpdate", "componentDidUpdate"})
      [] OTHER -> [none |-> 0]

\* shouldComponentUpdate(next) { return this.props.t !== next.props.t; }
Updaters(fn, value, arg) ==
    IF fn = "shouldComponentUpdate" THEN value.props.t # arg.props.t ELSE value

Act(type, action, ctx, w) ==
    CASE action = <<"event", "bump">> -> Result(w, <<Set(ctx.self, "n", ctx.state.n + 1)>>, <<>>)
      [] action = <<"event", "poke">> -> Result(w, <<Set(ctx.self, "k", 1)>>, <<>>)
      [] type = "M" /\ action = <<"setup", "m">> ->
           Nothing([w EXCEPT !.m[ctx.props.name] = @ + 1])
      [] type = "C" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.upd[ctx.props.name] = @ + 1,
                             !.du[ctx.props.name] = @ + IF action[2].t # ctx.props.t THEN 1 ELSE 0])
      [] type = "P" /\ action[1] = "componentDidUpdate" ->
           Nothing([w EXCEPT !.p[ctx.props.name] = @ + 1])
      [] OTHER -> Nothing(w)

\* With n renders of the owner after the mount, and any poke of C "a".
Compared ==
    Quiescent => \A a \in Instances("App") :
        LET n == StateOf(a).n
        IN /\ world.du = [a |-> n, b |-> 0]
           /\ world.m = [a |-> 1 + n, b |-> 1]
           /\ world.p = [a |-> n, b |-> 0]
           \* componentDidUpdate runs after every render of C, and a poke
           \* of C "a" is one more that is no change.
           /\ world.upd.b = n
           /\ world.upd.a >= n
=============================================================================

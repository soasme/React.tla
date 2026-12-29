------------------------------ MODULE Tearing ------------------------------
\* Two cells that read one price while a transition renders them. A plain
\* read can leave them showing different prices; useSyncExternalStore cannot.
EXTENDS React

CONSTANT Subscribed

App == Element("App", NoProps)
World == [price |-> 1]

Hooks(type, props) ==
    IF type = "App" THEN [shown |-> 0]
    ELSE IF Subscribed THEN WithHooks([none |-> 0], <<UseSyncExternalStore("price", <<>>)>>)
    ELSE [none |-> 0]

View(type, props, state, w) ==
    CASE type = "App" ->
           Output(IF state.shown = 0 THEN <<>>
                  ELSE <<KeyedElement("Cell", "a", NoProps),
                         KeyedElement("Cell", "b", NoProps)>>,
                  <<PassiveEffect("show", <<>>)>>, {})
      [] type = "Cell" ->
           Output(<<Element("Text", [price |-> IF Subscribed THEN state.price ELSE w.price])>>,
                  <<>>, {})
      [] type = "Text" -> Output(<<>>, <<>>, {})

Act(type, action, ctx, w) ==
    CASE action = <<"setup", "show">> ->
           Result(w, <<Transition(Set(ctx.self, "shown", 1))>>, <<>>)
      [] OTHER -> Nothing(w)

GetSnapshot(name, w, props) == w.price

Changes(w) == IF w.price = 1 THEN {Nothing([w EXCEPT !.price = 2])} ELSE {}

SamePrice ==
    Quiescent =>
        \A p, q \in Instances("Text") : PropsOf(p).price = PropsOf(q).price
=============================================================================

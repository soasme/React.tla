------------------------------ MODULE DomNodes ------------------------------
(***************************************************************************)
(* What Do reads of the DOM (issue #98), as react-dom 18.3.1 and 19.3.1    *)
(* show it, where a conformance scenario does not reach: a deleted         *)
(* component with two elements at its root has the first removed before    *)
(* the cleanups of the second, and a portal's elements are in another      *)
(* container. Closest and the id of the owner too.                         *)
(***************************************************************************)
EXTENDS React

Named(name, element) == WithAttributes(element, [name |-> name])

App == Element("App", NoProps)
World == [l |-> <<>>, r1 |-> <<>>, r2 |-> <<>>, found |-> <<>>]

View(type, props, state, w) ==
    IF type = "App"
    THEN Output(<<DomElement([name |-> "group"],
                    IF state.n = 1 THEN <<>>
                    ELSE <<Element("Two", NoProps),
                           Portal("p", <<DomElement([name |-> "far"], <<Text("f")>>)>>),
                           Text("g")>>)>>,
                <<>>, IF state.n = 0 THEN {"close", "find"} ELSE {})
    ELSE Output(<<Named("one", Host(RefCallback("r1", <<>>), <<Text("a")>>)),
                  Named("two", Host(RefCallback("r2", <<>>), <<Text("b")>>))>>,
                <<LayoutEffect("l", <<>>)>>, {})

Hooks(type, props) == IF type = "App" THEN [n |-> 0] ELSE [none |-> 0]

Names(nodes) == [i \in 1..Len(nodes) |-> nodes[i].attrs.name]
Index(nodes, name) == CHOOSE i \in 1..Len(nodes) : nodes[i].attrs.name = name

Act(type, action, ctx, w) ==
    LET dom == DomNodes(ctx)
    IN CASE action = <<"event", "close">> -> Result(w, <<Set(ctx.self, "n", 1)>>, <<>>)
         [] action = <<"event", "find">> ->
              Nothing([w EXCEPT !.found =
                  <<Closest(dom, Index(dom, "two"), LAMBDA n : n.attrs.name = "group"),
                    dom[1].text, dom[Index(dom, "far")].up,
                    dom[1].by = ctx.self, dom[2].by = ctx.self>>])
         [] action = <<"cleanup", "l">> -> Nothing([w EXCEPT !.l = Names(dom)])
         [] action = <<"cleanup", "r1">> -> Nothing([w EXCEPT !.r1 = Names(dom)])
         [] action = <<"cleanup", "r2">> -> Nothing([w EXCEPT !.r2 = Names(dom)])
         [] OTHER -> Nothing(w)

All == <<"group", "one", "two", "far">>

Seen ==
    /\ world.l # <<>> => world.l = All
    /\ world.r1 # <<>> => world.r1 = All
    /\ world.r2 # <<>> => world.r2 = <<"group", "two", "far">>
    /\ world.found # <<>> =>
          world.found = <<1, <<"a", "b", "g">>, 0, TRUE, FALSE>>
    \* The deletion happened, so the above was not for nothing.
    /\ (Quiescent /\ \E p \in Instances("App") : StateOf(p).n = 1) => world.r2 # <<>>
=============================================================================

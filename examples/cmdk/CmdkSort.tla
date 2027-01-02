------------------------------ MODULE CmdkSort ------------------------------
(***************************************************************************)
(* cmdk 1.1.1 (tag v1.1.1, fb4ea04e), cmdk/src/index.tsx: after a search,  *)
(* `sort()` ranks the groups by their best item and moves the element of   *)
(* each to the end of its list, so the best group comes first.             *)
(*                                                                         *)
(* It finds the element of a group with querySelector, by a data-value     *)
(* that `useValue` wrote to the node: the group's `value` (or heading).    *)
(* What it looks for is the group's id, from useId. It finds nothing, so   *)
(* no group moves.                                                         *)
(*                                                                         *)
(* This needs the DOM: which element is in it, as React committed it. What *)
(* the code writes to a node is in `world`, by the id of the node. Left    *)
(* out: the items, the search, the store; a group has one score.           *)
(***************************************************************************)
EXTENDS React, Naturals, Sequences

CONSTANT
  FixLookup  \* look for the group by its value, which is what data-value holds

Groups == 1..2

\* useId() of a group, and its value prop: they are never equal.
Id(g) == 10 + g
Value(g) == g

\* After the search the second group has the better item: it has to come first.
Ranked == <<2, 1>>

App == Element("Command", NoProps)

World == [data |-> {},     \* setAttribute('data-value'): the id of the node and the value
          order |-> <<1, 2>>,  \* the groups in the DOM, as the code has moved them
          sorted |-> FALSE]

View(type, props, state, w) ==
  IF type = "Command"
  THEN Output(<<DomElement([list |-> 0],
                  <<Element("Group", [g |-> 1]), Element("Group", [g |-> 2])>>)>>,
              <<>>, IF w.sorted THEN {} ELSE {"search"})
  ELSE Output(<<DomElement([group |-> props.g], <<Text(props.g)>>)>>,
              <<LayoutEffect("value", <<>>)>>, {})

Hooks(type, props) == [none |-> 0]

\* querySelector(`[cmdk-group][data-value="${key}"]`), the index of the element or 0.
Find(w, d, key) ==
  LET found == {n \in DOMAIN d : /\ "group" \in DOMAIN d[n].attrs
                                 /\ \E r \in w.data : r.id = d[n].id /\ r.v = key}
  IN IF found = {} THEN 0 ELSE CHOOSE n \in found : TRUE

\* The ranked groups, each moved to the end if it is found.
RECURSIVE Sort(_, _, _, _)
Sort(w, d, ranked, order) ==
  IF ranked = <<>> THEN order
  ELSE LET g == Head(ranked)
           n == Find(w, d, IF FixLookup THEN Value(g) ELSE Id(g))
           moved == IF n = 0 THEN order
                    ELSE Append(SelectSeq(order, LAMBDA x : x # g), g)
       IN Sort(w, d, Tail(ranked), moved)

Act(type, action, ctx, w) ==
  LET d == DomNodes(ctx)
      mine == SelectSeq(d, LAMBDA n : n.by = ctx.self)
  IN CASE action = <<"setup", "value">> ->
            Nothing([w EXCEPT !.data = @ \cup {[id |-> mine[1].id, v |-> Value(ctx.props.g)]}])
       [] action = <<"event", "search">> ->
            Nothing([w EXCEPT !.order = Sort(w, d, Ranked, @), !.sorted = TRUE])
       [] OTHER -> Nothing(w)

\* The group with the best item comes first.
BestFirst == world.sorted => Head(world.order) = Head(Ranked)
=============================================================================

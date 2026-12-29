------------------------- MODULE ComboboxHighlight -------------------------
(***************************************************************************)
(* The highlighted index of useCombobox in downshift 9.7.7, over a list of *)
(* items that changes, and the scroll that follows it (src/hooks/          *)
(* useCombobox/reducer.ts, src/hooks/utils/useScrollIntoView.ts, the       *)
(* getItemProps of index.ts). Quoted, not copied:                           *)
(*                                                                          *)
(*   const shouldScrollRef = useRef(true)                                   *)
(*   useIsomorphicLayoutEffect(() => {                                      *)
(*     if (highlightedIndex < 0 || !isOpen || !Object.keys(itemsRef.current)*)
(*          .length) return                                                 *)
(*     if (shouldScrollRef.current) { ...scrollIntoView(item, menu) }       *)
(*     else shouldScrollRef.current = true                                  *)
(*   }, [highlightedIndex])                                                 *)
(*   preventScroll() { shouldScrollRef.current = false }                    *)
(*   onMouseMove: () => { if (isTouchEnd || index === stateRef.current      *)
(*       .highlightedIndex) return; preventScroll();                        *)
(*       dispatch({type: ItemMouseMove, index, disabled}) }                 *)
(*   ItemMouseMove: highlightedIndex = action.disabled ? -1 : action.index  *)
(*                                                                          *)
(* The menu is open, with three items (the second is disabled) or one: the  *)
(* parent's `items` prop changes ("shrink", "grow") and the reducer keeps   *)
(* highlightedIndex, which is an index. A keyboard handler, "down"          *)
(* (ArrowDown, circular, skips disabled items), and the mouse moving over   *)
(* item 0, 1 or 2 are the other events. useReducer is Reduce, so the        *)
(* reducer works on the latest state; stateRef.current is the closure's     *)
(* state, equal to it between renders.                                      *)
(*                                                                          *)
(* world.expect: a highlight came from the keyboard and has not been        *)
(* scrolled to yet. Fixed = TRUE clears shouldScrollRef when the            *)
(* highlight is removed too (the effect returns early), an items change     *)
(* clamps highlightedIndex, and a mouse move that leaves the highlight where *)
(* it is does not call preventScroll.                                        *)
(*                                                                          *)
(* Not modelled: the other keys, ItemClick, the touch events (isTouchEnd),  *)
(* the scroll itself (only whether it was asked for), the menu closing.     *)
(***************************************************************************)
EXTENDS React, Integers

CONSTANTS Fixed, MaxOps

App == Element("Combo", NoProps)

World == [ops |-> 0, expect |-> FALSE, scrolled |-> -2]

Disabled(n, i) == n = 3 /\ i = 1

\* getNonDisabledIndex(start, backwards = false, items, isItemDisabled, circular)
NonDisabled(n, start) ==
    LET fwd == {i \in start..(n - 1) : ~Disabled(n, i)}
        all == {i \in 0..(n - 1) : ~Disabled(n, i)}
        min(S) == CHOOSE i \in S : \A j \in S : i <= j
    IN IF fwd # {} THEN min(fwd) ELSE IF all # {} THEN min(all) ELSE -1

\* getHighlightedIndex(hl, 1, items, isItemDisabled, true)
Down(hl, n) ==
    IF n = 0 THEN -1
    ELSE LET start == IF hl < 0 \/ hl > n - 1 THEN -1 ELSE hl
             cur == IF start + 1 > n - 1 THEN 0 ELSE start + 1
             found == NonDisabled(n, cur)
         IN IF found = -1 THEN (IF start >= n THEN -1 ELSE start) ELSE found

Reducer(s, a) ==
    CASE a.type = "down" -> [s EXCEPT !.hl = Down(s.hl, a.n)]
      [] a.type = "mouse" -> [s EXCEPT !.hl = IF Disabled(a.n, a.i) THEN -1 ELSE a.i]

View(type, props, state, w) ==
    Output(<<>>,
           <<LayoutEffect("scroll", <<state.s.hl>>)>>,
           IF w.ops >= MaxOps THEN {}
           ELSE {"down", "shrink", "grow"} \union
                {"hover0", "hover1", "hover2"})

Hooks(type, props) == [s |-> [hl |-> -1], n |-> 3]

Act(type, action, ctx, w) ==
    LET n == ctx.state.n
        hl == ctx.state.s.hl
    IN CASE action[1] = "event" /\ w.ops >= MaxOps -> Nothing(w)
      [] action = <<"event", "down">> ->
           LET new == Down(hl, n)
           IN Result([w EXCEPT !.ops = @ + 1,
                               !.expect = IF new # hl /\ new >= 0 THEN TRUE ELSE @],
                     <<Reduce(ctx.self, "s", "r", [type |-> "down", n |-> n])>>, <<>>)
      [] action = <<"event", "shrink">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Set(ctx.self, "n", 1)>> \o
                  (IF Fixed /\ hl > 0 THEN <<Set(ctx.self, "s", [hl |-> 0])>> ELSE <<>>), <<>>)
      [] action = <<"event", "grow">> ->
           Result([w EXCEPT !.ops = @ + 1], <<Set(ctx.self, "n", 3)>>, <<>>)
      [] action[1] = "event" ->      \* hover0, hover1, hover2
           LET i == IF action[2] = "hover0" THEN 0
                    ELSE IF action[2] = "hover1" THEN 1 ELSE 2
                new == IF Disabled(n, i) THEN -1 ELSE i
           IN IF i >= n \/ i = hl \/ (Fixed /\ new = hl)
              THEN Nothing([w EXCEPT !.ops = @ + 1])
              ELSE Result([w EXCEPT !.ops = @ + 1],
                          <<SetRef(ctx.self, "shouldScroll", FALSE),
                            Reduce(ctx.self, "s", "r", [type |-> "mouse", i |-> i, n |-> n])>>,
                          <<>>)
      \* the layout effect of useScrollIntoView
      [] action = <<"setup", "scroll">> ->
           IF ctx.state.s.hl < 0 \/ ctx.state.n = 0 THEN
               Result(w, IF Fixed THEN <<SetRef(ctx.self, "shouldScroll", TRUE)>> ELSE <<>>, <<>>)
           ELSE IF ReadRef(ctx, "shouldScroll", TRUE)
                THEN Nothing([w EXCEPT !.expect = FALSE, !.scrolled = ctx.state.s.hl])
                ELSE Result(w, <<SetRef(ctx.self, "shouldScroll", TRUE)>>, <<>>)
      [] action = <<"cleanup", "scroll">> -> Nothing(w)

Apply1(fn, value, arg) == IF fn = "r" THEN Reducer(value, arg) ELSE value

----------------------------------------------------------------------------
\* A highlight that the keyboard moved is scrolled into view.
KeyboardHighlightScrolls == Quiescent => ~world.expect

\* The highlighted index points at an item that is rendered, so that
\* aria-activedescendant names an element that exists.
HighlightIsAnItem ==
    Quiescent => \A p \in Instances("Combo") : StateOf(p).s.hl < StateOf(p).n

Small == Bounded(1, 1)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     refs |-> refs,
     world |-> world]
====

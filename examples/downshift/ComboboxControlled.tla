------------------------- MODULE ComboboxControlled -------------------------
(***************************************************************************)
(* useCombobox of downshift 9.7.7 with a controlled selectedItem, the way   *)
(* its README shows it (src/hooks/utils/useEnhancedReducer.ts,              *)
(* src/hooks/useCombobox/utils/useControlledReducer.ts):                    *)
(*                                                                          *)
(*   const [sel, setSel] = useState(null)                                   *)
(*   const c = useCombobox({ items, selectedItem: sel,                      *)
(*       itemToKey: item => item.id,        // README, "itemToKey"         *)
(*       onSelectedItemChange: ({selectedItem}) => setSel(selectedItem) })  *)
(*                                                                          *)
(* The hook's two effects, in their order, quoted:                          *)
(*   useEffect(() => { if (lastAction && lastAction !== lastHandled) {      *)
(*       prevState = getState(prevStateRef.current, lastAction.props)       *)
(*       if (!isStateEqual(prevState, state))                               *)
(*         callOnChangeProps(lastAction, lastAction.props, prevState, state)*)
(*     } prevStateRef.current = state }, [state, lastAction, ...])          *)
(*   useEffect(() => { if (props.selectedItem === undefined) return         *)
(*     if (!isInitialMount) {                                               *)
(*       if (itemToKey(props.selectedItem) !==                              *)
(*           itemToKey(previousSelectedItemRef.current))                    *)
(*         dispatch({type: ControlledPropUpdatedSelectedItem,               *)
(*                   inputValue: itemToString(props.selectedItem)}) }       *)
(*     previousSelectedItemRef.current =                                    *)
(*       state.selectedItem === previousSelectedItemRef.current             *)
(*         ? props.selectedItem : state.selectedItem                        *)
(*   }, [state.selectedItem, props.selectedItem])                           *)
(*                                                                          *)
(* The reducer starts from getState(state, action.props) (action.props is  *)
(* the props at the time of the dispatch, here the component's `sel`). Two  *)
(* items, 1 and 2; 0 is null. The input shows item i, "" (0) or typed       *)
(* text (9). `r` is the hook's own reducer state (state.selectedItem is     *)
(* r.selected); `sel` is the parent's value.                                *)
(*                                                                          *)
(* StrictKey = TRUE: itemToKey reads a field of its argument, so calling it *)
(* with null throws. React.tla does not model an error thrown by an effect: *)
(* the effect sets world.crashed instead of calling it, and the invariant   *)
(* NoCrash reads that. The type of itemToKey in downshift is               *)
(* (item: Item | null) => any, and its default accepts null.                *)
(*                                                                          *)
(* isInitialMount is a ref that the first passive-effect flush sets to       *)
(* false, and StrictMode's replay sets to true and false again. A closure    *)
(* has the value the ref had when it rendered, which is the value the ref    *)
(* has when its effect runs if the "mount" effect is listed last, so         *)
(* world.inited is read there. (Making it state would add a render, and let  *)
(* an event come first.)                                                     *)
(*                                                                          *)
(* Not modelled: the other state (isOpen, highlightedIndex), the            *)
(* stateReducer, onInputValueChange, a parent that refuses a change, the    *)
(* selection by Enter or blur (all are the same reducer change of           *)
(* selectedItem).                                                           *)
(***************************************************************************)
EXTENDS React, Integers

CONSTANTS StrictKey, MaxOps

App == Element("Combo", NoProps)

World == [ops |-> 0, crashed |-> FALSE, pick |-> 0, typed |-> FALSE, inited |-> FALSE]

Reducer(r, a) ==
    LET base == [r EXCEPT !.selected = a.sel]       \* getState(state, action.props)
    IN CASE a.type = "pick" ->
              [base EXCEPT !.selected = a.i, !.input = a.i, !.n = @ + 1, !.prop = a.sel]
         [] a.type = "type" -> [base EXCEPT !.input = 9, !.n = @ + 1, !.prop = a.sel]
         [] a.type = "ctl" -> [base EXCEPT !.input = a.input, !.n = @ + 1, !.prop = a.sel]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("onChange", <<state.r.n>>),
             PassiveEffect("ctl", <<state.r.selected, state.sel>>),
             PassiveEffect("mount", <<>>)>>,
           IF w.ops >= MaxOps THEN {}
           ELSE {"pick1", "pick2", "type", "ext0", "ext1", "ext2"})

Hooks(type, props) ==
    [sel |-> 0,
     r |-> [selected |-> 0, input |-> 0, n |-> 0, prop |-> 0]]

Act(type, action, ctx, w) ==
    CASE action[1] = "event" /\ w.ops >= MaxOps -> Nothing(w)
      [] action = <<"event", "pick1">> \/ action = <<"event", "pick2">> ->
           LET i == IF action[2] = "pick1" THEN 1 ELSE 2
           IN Result([w EXCEPT !.ops = @ + 1, !.pick = i, !.typed = FALSE],
                     <<Reduce(ctx.self, "r", "r",
                              [type |-> "pick", i |-> i, sel |-> ctx.state.sel])>>, <<>>)
      [] action = <<"event", "type">> ->
           Result([w EXCEPT !.ops = @ + 1, !.typed = TRUE],
                  <<Reduce(ctx.self, "r", "r", [type |-> "type", sel |-> ctx.state.sel])>>, <<>>)
      [] action[1] = "event" ->      \* the parent sets selectedItem from outside
           LET i == IF action[2] = "ext0" THEN 0 ELSE IF action[2] = "ext1" THEN 1 ELSE 2
           IN Result([w EXCEPT !.ops = @ + 1,
                               !.pick = 0,
                               !.typed = IF i = ctx.state.sel THEN @ ELSE FALSE],
                     <<Set(ctx.self, "sel", i)>>, <<>>)
      [] action = <<"setup", "mount">> -> Nothing([w EXCEPT !.inited = TRUE])
      [] action = <<"cleanup", "mount">> -> Nothing([w EXCEPT !.inited = FALSE])
      \* callOnChangeProps: onSelectedItemChange({selectedItem}) => setSel(selectedItem)
      [] action = <<"setup", "onChange">> ->
           IF ctx.state.r.n = 0 \/ ctx.state.r.prop = ctx.state.r.selected THEN Nothing(w)
           ELSE Result(w, <<Set(ctx.self, "sel", ctx.state.r.selected)>>, <<>>)
      [] action = <<"cleanup", "onChange">> -> Nothing(w)
      \* useControlledReducer's effect
      [] action = <<"setup", "ctl">> ->
           LET prev == ReadRef(ctx, "prev", 0)
               sel == ctx.state.sel
               raw == ctx.state.r.selected
               newPrev == SetRef(ctx.self, "prev", IF raw = prev THEN sel ELSE raw)
           IN IF ~w.inited THEN Result(w, <<newPrev>>, <<>>)
              ELSE IF StrictKey /\ (sel = 0 \/ prev = 0)
              THEN Nothing([w EXCEPT !.crashed = TRUE])
              ELSE Result(w, IF sel # prev
                             THEN <<Reduce(ctx.self, "r", "r",
                                           [type |-> "ctl", input |-> sel, sel |-> sel]), newPrev>>
                             ELSE <<newPrev>>, <<>>)
      [] action = <<"cleanup", "ctl">> -> Nothing(w)

Apply1(fn, value, arg) == IF fn = "r" THEN Reducer(value, arg) ELSE value

----------------------------------------------------------------------------
\* The hook never throws while the user picks and the parent selects.
NoCrash == ~world.crashed

\* After the user picks an item, the parent holds it, unless it has set
\* another since.
ParentFollowsPick == (Quiescent /\ ~world.crashed /\ world.pick # 0) =>
    \A p \in Instances("Combo") : StateOf(p).sel = world.pick

\* The input shows the selected item, unless the user typed since.
InputFollowsSelection == (Quiescent /\ ~world.crashed /\ ~world.typed) =>
    \A p \in Instances("Combo") : StateOf(p).r.input = StateOf(p).sel

Small == Bounded(1, 1)

\* A click or a parent's change comes when React has finished the work the last
\* one caused. (Without this, a second click can land between an effect's
\* setSel and its render, and then the later update wins, as it should.)
Settled == world'.ops # world.ops => Quiescent

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     refs |-> refs,
     world |-> world]
====

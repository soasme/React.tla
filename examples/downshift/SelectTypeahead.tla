------------------------- MODULE SelectTypeahead -------------------------
(***************************************************************************)
(* useSelect of downshift 9.7.7: the typeahead (src/hooks/useSelect/       *)
(* reducer.ts, case ToggleButtonKeyDownCharacter, and                       *)
(* utils/getItemIndexByCharacterKey.ts), the keysSoFar timer (index.ts) and *)
(* the aria-selected of getItemProps. Quoted, not copied:                   *)
(*                                                                          *)
(*   inputValue = state.inputValue + key       // "keysSoFar"               *)
(*   offsetIndex = (index + highlightedIndex                               *)
(*                  + (keysSoFar.length < 2 ? 1 : 0)) % items.length       *)
(*   item = items[offsetIndex]  // undefined for a negative offsetIndex     *)
(*   useEffect(() => { clearTimeoutRef.current = debounce(dispatch =>      *)
(*       dispatch({type: FunctionSetInputValue, inputValue: ''}), 500)     *)
(*     return () => clearTimeoutRef.current?.cancel() }, [])               *)
(*   useEffect(() => { if (!inputValue) return;                             *)
(*       clearTimeoutRef.current?.(dispatch) }, [dispatch, inputValue])     *)
(*   'aria-selected': item === selectedItem                                 *)
(*                                                                          *)
(* The select is a useReducer: dispatch(action) is Reduce, so the next      *)
(* state is worked out from the latest state, as in downshift. An item is a *)
(* key (the first character is enough, see Items) and a version: "refetch"  *)
(* replaces every item object by a new one with the same key and text, as a *)
(* list that is fetched again does. JavaScript's `%` keeps the sign of the  *)
(* left side: JsMod. TLA+'s `%` does not, and would hide the bug.           *)
(*                                                                          *)
(* Events: toggle (the button), key_a / key_b (a character), leave (the     *)
(* mouse leaves the menu: highlightedIndex -1), pick0..2 (click an item),   *)
(* refetch. world.last is the kind of the last action.                       *)
(*                                                                          *)
(* Fixed = TRUE: the search starts after the highlighted item and wraps,    *)
(* with no negative index; aria-selected compares the keys (itemToKey).     *)
(*                                                                          *)
(* Not modelled: disabled items, Home/End/arrows, the other state changes   *)
(* (ItemMouseMove...), the space key, getA11yStatusMessage.                 *)
(***************************************************************************)
EXTENDS React, Integers, Sequences, FiniteSets

CONSTANTS Items, Fixed, MaxOps   \* Items: a sequence of texts, each a sequence of characters

App == Element("Select", NoProps)

\* Avocado, Cherry, Banana: the first one or two characters of each.
TestItems == << <<"a">>, <<"c">>, <<"b", "a">> >>

World == [gen |-> 0, ops |-> 0]

N == Len(Items)
Pos == 1..N

JsMod(a, b) == IF a >= 0 THEN a % b ELSE -((-a) % b)

StartsWith(text, keys) ==
    Len(keys) <= Len(text) /\ SubSeq(text, 1, Len(keys)) = keys

\* getItemIndexByCharacterKey: the index (0-based, -1 for none) it returns.
ByChar(keys, h) ==
    LET step == IF Len(keys) < 2 THEN 1 ELSE 0
        off(i) == IF Fixed THEN ((i + h + step) % N)   \* TLA+ `%` is never negative
                  ELSE JsMod(i + h + step, N)
        good == {i \in 0..(N - 1) : off(i) >= 0 /\ StartsWith(Items[off(i) + 1], keys)}
        min == CHOOSE i \in good : \A j \in good : i <= j
    IN IF good = {} THEN h ELSE off(min)

IndexOfKey(sel) == IF sel = 0 THEN -1 ELSE sel - 1     \* selected is an item number, 0 for none

Reducer(s, a) ==
    CASE a.type = "toggle" ->
           [s EXCEPT !.open = ~@,
                     !.hl = IF s.open THEN -1 ELSE IndexOfKey(s.selKey),
                     !.last = "other"]
      [] a.type = "key" ->
           LET keys == s.keys \o <<a.ch>>
               prev == IF ~s.open /\ s.selKey # 0 THEN IndexOfKey(s.selKey) ELSE s.hl
           IN [s EXCEPT !.keys = keys, !.hl = ByChar(keys, prev), !.open = TRUE,
                        !.last = "type"]
      [] a.type = "leave" -> [s EXCEPT !.hl = -1, !.last = "other"]
      [] a.type = "pick" ->
           [s EXCEPT !.selKey = a.i + 1, !.selVer = s.ver, !.open = FALSE, !.hl = -1,
                     !.last = "other"]
      [] a.type = "refetch" -> [s EXCEPT !.ver = @ + 1, !.last = "other"]
      [] a.type = "clear" -> [s EXCEPT !.keys = <<>>, !.last = "other"]

View(type, props, state, w) ==
    Output(<<>>,
           <<PassiveEffect("timer", <<state.s.keys>>)>>,
           IF w.ops >= MaxOps THEN {}
           ELSE {"toggle", "key_a", "key_b", "leave", "refetch"} \union
                (IF state.s.open THEN {"pick0", "pick1", "pick2"} ELSE {}))

Hooks(type, props) ==
    [s |-> [open |-> FALSE, hl |-> -1, keys |-> <<>>, selKey |-> 0, selVer |-> 0,
            ver |-> 0, last |-> "other"]]

Act(type, action, ctx, w) ==
    CASE action[1] = "event" /\ w.ops >= MaxOps -> Nothing(w)
      [] action = <<"event", "toggle">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r", [type |-> "toggle"])>>, <<>>)
      [] action = <<"event", "key_a">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r", [type |-> "key", ch |-> "a"])>>, <<>>)
      [] action = <<"event", "key_b">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r", [type |-> "key", ch |-> "b"])>>, <<>>)
      [] action = <<"event", "leave">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r", [type |-> "leave"])>>, <<>>)
      [] action = <<"event", "refetch">> ->
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r", [type |-> "refetch"])>>, <<>>)
      [] action[1] = "event" ->      \* pick0, pick1, pick2
           Result([w EXCEPT !.ops = @ + 1],
                  <<Reduce(ctx.self, "s", "r",
                           [type |-> "pick",
                            i |-> IF action[2] = "pick0" THEN 0
                                  ELSE IF action[2] = "pick1" THEN 1 ELSE 2])>>, <<>>)
      \* the effect on inputValue: clearTimeoutRef.current?.(dispatch), a debounce
      [] action = <<"setup", "timer">> ->
           IF ctx.state.s.keys = <<>> THEN Nothing(w)
           ELSE Result([w EXCEPT !.gen = @ + 1], <<>>, <<Task("clear", w.gen + 1)>>)
      [] action = <<"cleanup", "timer">> -> Nothing(w)
      [] action[1] = "task" ->
           IF action[3] # w.gen THEN Nothing(w)
           ELSE Result(w, <<Reduce(ctx.self, "s", "r", [type |-> "clear"])>>, <<>>)

Apply1(fn, value, arg) == IF fn = "r" THEN Reducer(value, arg) ELSE value

----------------------------------------------------------------------------
\* After a character key, if an item starts with the keys typed so far, one
\* of those is highlighted (the first one after the highlighted item).
TypeaheadFindsMatch ==
    Quiescent =>
        \A p \in Instances("Select") :
            LET s == StateOf(p).s
            IN (s.last = "type" /\ \E i \in Pos : StartsWith(Items[i], s.keys)) =>
                  /\ s.hl >= 0
                  /\ StartsWith(Items[s.hl + 1], s.keys)

\* aria-selected of an item (an object of version `ver` and key `i`).
AriaSelected(s, i) ==
    IF Fixed THEN s.selKey = i
    ELSE s.selKey = i /\ s.selVer = s.ver

\* While the menu is open, the item that was picked reports itself selected.
SelectedItemIsMarked ==
    Quiescent =>
        \A p \in Instances("Select") :
            LET s == StateOf(p).s
            IN (s.open /\ s.selKey # 0) => AriaSelected(s, s.selKey)

Small == Bounded(1, 3)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     tasks |-> [n \in DOMAIN tasks |-> <<tasks[n].name, tasks[n].arg>>],
     world |-> world]
====

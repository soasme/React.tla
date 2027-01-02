------------------------------ MODULE Cmdk ------------------------------
(***************************************************************************)
(* cmdk 1.1.1 (tag v1.1.1, fb4ea04e), cmdk/src/index.tsx: the selected     *)
(* item and the search of <Command> over its store.                        *)
(*                                                                         *)
(*   <Command value? onValueChange loop shouldFilter>                      *)
(*     <Command.Input/>                                                    *)
(*     <Command.List>{items.map(i => <Command.Item key value/>)}</...>     *)
(*                                                                         *)
(* Command keeps its state in refs (`state.current`), subscribes every     *)
(* Item and Input to it with useSyncExternalStore (useCmdk), and runs      *)
(* work "on the next layout effect" with useScheduleLayoutEffect: a Map    *)
(* from a number to a function, and a setState({}) that makes Command run  *)
(* its layout effect, which calls every function and empties the Map.      *)
(*                                                                         *)
(* The store is `world`. Modelled: search, value (the selected item's      *)
(* value), selectedItemId, filtered.items (a score), allItems, allGroups   *)
(* (one group), ids, the value ref of each Item (useValue), the schedule   *)
(* Map with its numbers 1 to 4 and 7 and its insertion order, the DOM of   *)
(* the items (their order, aria-selected and textContent as React commits  *)
(* them, and data-value, which useValue writes), pointer selection,        *)
(* ArrowDown and ArrowUp with `loop`, a controlled `value` and its layout  *)
(* effect, onValueChange, an item that is added, removed, renamed or       *)
(* replaced, StrictMode.                                                   *)
(*                                                                         *)
(* A search is 0 (empty), 1 or 2; an item with value v matches search q    *)
(* when q = 0 or v and q have the same parity (the real score is a number  *)
(* from command-score; only match or not matters here).                    *)
(*                                                                         *)
(* Left out: sorting of the DOM and scroll, groups' order, disabled items, *)
(* forceMount, a controlled Input value, keywords, Command.Dialog (Radix   *)
(* unmounts the whole Command on close, so its store is new on open),      *)
(* Loading and Empty, vim keys, Home and End, asChild.                     *)
(* The store is read by React.tla's useSyncExternalStore, which tells      *)
(* subscribers about every change of the snapshot, not only at emit().     *)
(***************************************************************************)
EXTENDS React, FiniteSets, Naturals, Sequences, TLC

CONSTANTS
  Controlled,  \* <Command value={value} onValueChange={...}>, else uncontrolled
  Reject,      \* the parent of a controlled Command never accepts a new value
  Loop,        \* <Command loop>
  Events,      \* which changes of the item list the parent can make
  Infer,       \* items with element children and no `value`: their value is the textContent
  MaxKey,      \* keys and values go up to MaxKey
  MaxOps,      \* changes of the item list the parent makes
  FixSel,      \* after an item is added, removed or renamed: select the first if none is
  FixCtl,      \* a controlled Command does not change its own value
  FixCb,       \* onValueChange is also called when uncontrolled
  FixGrp,      \* the cleanup of an item removes it from allGroups
  FixInfer,    \* an item whose value is inferred registers it also when it is hidden
  FixDesc      \* selectedItemId is the item that has the value, and a controlled `value` sets it too

Keys == 1..MaxKey

\* The root: path of <<[k |-> "", i |-> 1]>>, first mount.
AppSelf == [path |-> <<[k |-> "", i |-> 1]>>, gen |-> 1]

App == Element("App", NoProps)


World ==
  [search |-> 0,
   value |-> IF Controlled THEN 1 ELSE 0,   \* state.current.value, 0 for ''
   selId |-> 0,                              \* state.current.selectedItemId
   ids |-> [k \in Keys |-> 0],               \* ids.current: id -> value
   score |-> [k \in Keys |-> -1],            \* filtered.items: id -> score
   all |-> {},                               \* allItems
   grp |-> {},                               \* allGroups.get(groupId)
   valRef |-> [k \in Keys |-> 0],            \* the ref of useValue
   data |-> [k \in Keys |-> 0],              \* data-value of the items, 0: none
   fns |-> <<>>,                             \* the Map of useScheduleLayoutEffect
   ver |-> 0,                                \* the state `s` that it sets
   pr |-> [ctl |-> Controlled],              \* propsRef.current
   reported |-> 0,                           \* last value given to onValueChange
   ops |-> 0]

Score(v, q) == IF v = 0 THEN 0 ELSE IF q = 0 THEN 1 ELSE IF v % 2 = q % 2 THEN 1 ELSE 0

\* The elements of the items, in the order of the DOM (d is DomNodes(ctx)).
Items(d) == SelectSeq(d, LAMBDA n : "item" \in DOMAIN n.attrs)
Rendered(d) == {Items(d)[i].attrs.item : i \in DOMAIN Items(d)}
SelSet(d) ==
  LET found == SelectSeq(Items(d), LAMBDA n : n.attrs.selected)
  IN {found[i].attrs.item : i \in DOMAIN found}
\* getSelectedItem(): the first item with aria-selected
SelectedKey(d) ==
  LET found == SelectSeq(Items(d), LAMBDA n : n.attrs.selected)
  IN IF found = <<>> THEN 0 ELSE found[1].attrs.item
\* getAttribute('data-value'), which cmdk sets on the node itself
DataValue(w, n) == w.data[n.attrs.item]

----------------------------------------------------------------------------
(* The store. Each operator returns the new world and the updates for the *)
(* parent, as [w, up].                                                    *)

Done(w) == [w |-> w, up |-> <<>>]

\* schedule(id, cb): fns.current.set(id, cb); setState({}). A key that is
\* there keeps its place in the Map.
Sched(w, id, a) ==
  LET at == {i \in DOMAIN w.fns : w.fns[i].id = id}
  IN [w EXCEPT !.fns = IF at = {} THEN Append(@, [id |-> id, a |-> a])
                       ELSE [@ EXCEPT ![CHOOSE i \in at : TRUE] = [id |-> id, a |-> a]],
               !.ver = @ + 1]

\* filterItems()
Filter(w) ==
  IF w.search = 0 THEN w
  ELSE [w EXCEPT !.score = [k \in Keys |->
         IF k \in w.all THEN Score(w.ids[k], w.search) ELSE w.score[k]]]

\* store.setState('value', v). Controlled: onValueChange, and no emit.
SetValue(w, v) ==
  IF w.value = v THEN Done(w)
  ELSE LET w1 == [w EXCEPT !.value = IF FixCtl /\ w.pr.ctl THEN @ ELSE v]
           w2 == Sched(w1, 7, 0)
       IN IF w.pr.ctl
          THEN [w |-> [w2 EXCEPT !.reported = v],
                up |-> IF Reject THEN <<>> ELSE <<Set(AppSelf, "val", v)>>]
          ELSE IF FixCb THEN [w |-> [w2 EXCEPT !.reported = v], up |-> <<>>]
          ELSE Done(w2)

\* selectFirstItem()
SelFirst(w, d) ==
  IF Items(d) = <<>> THEN SetValue(w, 0)
  ELSE SetValue(w, DataValue(w, Items(d)[1]))

\* store.setState('search', q)
SetSearch(w, q) ==
  IF w.search = q THEN Done(w)
  ELSE Done(Sched(Filter([w EXCEPT !.search = q]), 1, 0))   \* sort() is not modelled

\* The fix: the shown item that has the value, not the one the DOM says is selected.
SelIdOf(w, d) ==
  LET byValue == {k \in Rendered(d) : w.value # 0 /\ w.valRef[k] = w.value}
  IN IF byValue = {} THEN 0 ELSE CHOOSE k \in byValue : \A j \in byValue : k <= j

\* What one function of the Map does.
Exec(w, e, d) ==
  CASE e.id = 1 -> SelFirst(w, d)
    [] e.id = 2 -> LET w1 == IF FixDesc THEN [w EXCEPT !.selId = SelIdOf(w, d)] ELSE w
                   IN IF FixSel /\ SelSet(d) = {} /\ Rendered(d) # {} THEN SelFirst(w1, d) ELSE Done(w1)
    [] e.id = 3 -> LET w1 == Filter(w)
                   IN IF w1.value = 0 \/ (FixSel /\ SelSet(d) = {} /\ Rendered(d) # {})
                      THEN SelFirst(w1, d) ELSE Done(w1)
    [] e.id = 4 -> LET w1 == Filter(w)
                   IN IF e.a.sel = e.a.id \/ (FixSel /\ SelSet(d) = {} /\ Rendered(d) # {})
                      THEN SelFirst(w1, d) ELSE Done(w1)
    \* state.current.selectedItemId = getSelectedItem()?.id: the DOM still has the
    \* previous aria-selected, as this runs before the render that updates it
    [] e.id = 7 -> Done([w EXCEPT !.selId = IF FixDesc THEN SelIdOf(w, d) ELSE SelectedKey(d)])

\* fns.current.forEach(f => f()); fns.current = new Map(). A function that
\* schedules a number not yet in the Map is run too, in this loop.
RECURSIVE Drain(_, _, _, _)
Drain(w, i, up, d) ==
  IF i > Len(w.fns) THEN [w |-> [w EXCEPT !.fns = <<>>, !.ver = 0], up |-> up]
  ELSE LET r == Exec(w, w.fns[i], d) IN Drain(r.w, i + 1, up \o r.up, d)

----------------------------------------------------------------------------
(* The components. *)

Fresh(items, from) ==
  [i \in DOMAIN items |-> [k |-> from + i - 1, v |-> from + i - 1, infer |-> items[i].infer]]

View(type, props, state, w) ==
  IF type = "App"
  THEN LET room == state.next <= MaxKey /\ Len(state.items) < 3 /\ w.ops < MaxOps
       IN Output(<<Element("Command", [items |-> state.items, ctl |-> Controlled, val |-> state.val])>>,
                 <<>>,
                 Events \cap ((IF room THEN {"add"} \cup (IF Infer THEN {"addInfer"} ELSE {}) ELSE {}) \cup
                 (IF w.ops < MaxOps /\ state.items # <<>>
                  THEN {"removeFirst", "rename"} ELSE {}) \cup
                 (IF w.ops < MaxOps /\ state.items # <<>>
                     /\ state.next + Len(state.items) - 1 <= MaxKey
                  THEN {"swap"} ELSE {})))
  ELSE IF type = "Command"
  THEN Output([i \in DOMAIN props.items |->
                 KeyedElement("Item", ToString(props.items[i].k), props.items[i])],
              <<EveryRender(LayoutEffect("props", <<>>)),
                LayoutEffect("run", <<state.sched>>),
                LayoutEffect("ctl", <<props.val>>)>>,
              {"s0", "s1", "s2", "down", "up"})
  ELSE \* Item: the element is in the DOM when `render` is true
       Output(IF state.rend
              THEN <<DomElement([item |-> props.k, selected |-> state.sel], <<Text(props.k)>>)>>
              ELSE <<>>,
              <<LayoutEffect("item", <<>>),
                EveryRender(LayoutEffect("val", <<>>))>>,
              IF state.rend THEN {"hover"} ELSE {})

Hooks(type, props) ==
  IF type = "App"
  THEN [items |-> <<[k |-> 1, v |-> 1, infer |-> FALSE], [k |-> 2, v |-> 2, infer |-> FALSE]>>,
        val |-> IF Controlled THEN 1 ELSE 0, next |-> 3]
  ELSE IF type = "Command"
  THEN WithHooks([none |-> 0],
         <<UseSyncExternalStore("sched", <<>>), UseSyncExternalStore("selId", <<>>)>>)
  ELSE WithHooks([none |-> 0],
         <<UseSyncExternalStore("rend", <<>>), UseSyncExternalStore("sel", <<>>)>>)

\* getSnapshot of each useCmdk(selector)
Snapshot(name, w, props) ==
  CASE name = "sched" -> w.ver
    [] name = "selId" -> w.selId
    \* state.search empty or state.filtered.items.get(id) > 0
    [] name = "rend" -> w.search = 0 \/ w.score[props.k] > 0
    \* state.value && state.value === value.current
    [] name = "sel" -> w.value # 0 /\ w.value = w.valRef[props.k]

Act(type, action, ctx, w) ==
  LET k == IF type = "Item" THEN ctx.props.k ELSE 0
      d == DomNodes(ctx)
      \* ref.current of an Item
      mine == SelectSeq(d, LAMBDA n : n.by = ctx.self)
      ops == [w EXCEPT !.ops = @ + 1]
  IN
  CASE type = "App" /\ action = <<"event", "add">> ->
         Result(ops, <<Set(ctx.self, "items", Append(ctx.state.items,
                         [k |-> ctx.state.next, v |-> ctx.state.next, infer |-> FALSE])),
                       Set(ctx.self, "next", ctx.state.next + 1)>>, <<>>)
    [] type = "App" /\ action = <<"event", "addInfer">> ->
         Result(ops, <<Set(ctx.self, "items", Append(ctx.state.items,
                         [k |-> ctx.state.next, v |-> ctx.state.next, infer |-> TRUE])),
                       Set(ctx.self, "next", ctx.state.next + 1)>>, <<>>)
    [] type = "App" /\ action = <<"event", "removeFirst">> ->
         Result(ops, <<Set(ctx.self, "items", Tail(ctx.state.items))>>, <<>>)
    [] type = "App" /\ action = <<"event", "swap">> ->   \* every item gets a new key
         Result(ops, <<Set(ctx.self, "items", Fresh(ctx.state.items, ctx.state.next)),
                       Set(ctx.self, "next", ctx.state.next + Len(ctx.state.items))>>, <<>>)
    [] type = "App" /\ action = <<"event", "rename">> ->  \* the first item's value changes
         Result(ops, <<Set(ctx.self, "items",
                           [ctx.state.items EXCEPT ![1] = [@ EXCEPT !.v = ctx.state.next, !.infer = FALSE]]),
                       Set(ctx.self, "next", ctx.state.next + 1)>>, <<>>)
    \* useAsRef: ref.current = props, in a layout effect after the children's
    [] type = "Command" /\ action = <<"setup", "props">> ->
         Nothing([w EXCEPT !.pr = [ctl |-> ctx.props.ctl]])
    \* useScheduleLayoutEffect's effect
    [] type = "Command" /\ action = <<"setup", "run">> ->
         LET r == Drain(w, 1, <<>>, d) IN Result(r.w, r.up, <<>>)
    \* if (value !== undefined) { state.current.value = value.trim(); store.emit() }
    [] type = "Command" /\ action = <<"setup", "ctl">> ->
         IF ctx.props.ctl
         THEN LET w1 == [w EXCEPT !.value = ctx.props.val]
              IN Nothing(IF FixDesc THEN Sched(w1, 7, 0) ELSE w1)
         ELSE Nothing(w)
    [] type = "Command" /\ action[1] = "event" /\ action[2] \in {"s0", "s1", "s2"} ->
         LET r == SetSearch(w, CHOOSE q \in 0..2 : action[2] = "s" \o ToString(q))
         IN Result(r.w, r.up, <<>>)
    [] type = "Command" /\ action[1] = "event" /\ action[2] \in {"down", "up"} ->
         LET R == Rendered(d)
             n == Cardinality(R)
             sk == SelectedKey(d)
             idx == IF sk = 0 THEN -1 ELSE Cardinality({j \in R : j < sk})
             t == idx + (IF action[2] = "down" THEN 1 ELSE -1)
             to == IF Loop THEN (IF t < 0 THEN n - 1 ELSE IF t = n THEN 0 ELSE t) ELSE t
         IN IF to < 0 \/ to >= n THEN Nothing(w)
            ELSE LET r == SetValue(w, DataValue(w, Items(d)[to + 1]))
                 IN Result(r.w, r.up, <<>>)
    \* useLayoutEffect(() => { if (!forceMount) return context.item(id, groupId) }, [forceMount])
    [] type = "Item" /\ action = <<"setup", "item">> ->
         Nothing(Sched([w EXCEPT !.all = @ \cup {k}, !.grp = @ \cup {k}], 3, 0))
    [] type = "Item" /\ action = <<"cleanup", "item">> ->
         Nothing(Sched([w EXCEPT !.ids[k] = 0, !.all = @ \ {k}, !.score[k] = -1,
                                  !.grp = IF FixGrp THEN @ \ {k} ELSE @, !.data[k] = 0],
                       4, [sel |-> SelectedKey(d), id |-> k]))
    \* useValue's layout effect, after every render
    [] type = "Item" /\ action = <<"setup", "val">> ->
         LET v == IF ctx.props.infer /\ ~FixInfer
                  THEN (IF mine # <<>> THEN mine[1].text[1] ELSE w.valRef[k])   \* ref.current.textContent
                  ELSE ctx.props.v
             w1 == IF v # w.ids[k]
                   THEN Sched([w EXCEPT !.ids[k] = v, !.score[k] = Score(v, w.search)], 2, 0)
                   ELSE w
         IN Nothing([w1 EXCEPT !.valRef[k] = v,
                               \* b.current?.setAttribute. With no node, the next one has none.
                               !.data[k] = IF mine # <<>> THEN v ELSE 0])
    \* onPointerMove = select: store.setState('value', value.current, true)
    [] type = "Item" /\ action = <<"event", "hover">> ->
         LET r == SetValue(w, w.valRef[k]) IN Result(r.w, r.up, <<>>)
    [] OTHER -> Nothing(w)

----------------------------------------------------------------------------
(* What must hold. *)

Settled == Quiescent /\ world.fns = <<>>
TheApp == CHOOSE p \in Instances("App") : TRUE
Screen == CommittedDom

\* Uncontrolled: while any item is shown, one is selected (Enter selects it).
SomethingSelected ==
  (Settled /\ ~Controlled) => (Rendered(Screen) # {} => SelSet(Screen) # {})

\* The input's aria-activedescendant names the item that is selected.
ActiveDescendant ==
  Settled => \A p \in Instances("Command") : StateOf(p).selId = SelectedKey(Screen)

\* Controlled: the item that shows as selected has the value the parent holds.
ControlledShown ==
  (Settled /\ Controlled) =>
     \A i \in DOMAIN Items(Screen) : Items(Screen)[i].attrs.selected =>
        DataValue(world, Items(Screen)[i]) = StateOf(TheApp).val

\* Uncontrolled: onValueChange has been told the selected value.
CallbackTold ==
  (Settled /\ ~Controlled) => world.value = world.reported

\* allGroups holds only items that are mounted.
NoGroupLeak == Settled => world.grp \subseteq world.all

\* Each item that matches the search is shown.
MatchesShown ==
  Settled => \A i \in DOMAIN StateOf(TheApp).items :
     LET it == StateOf(TheApp).items[i]
     IN (\E p \in Instances("Item") : PropsOf(p).k = it.k) =>
        ((it.k \in Rendered(Screen)) = (world.search = 0 \/ Score(it.v, world.search) > 0))

Small == Bounded(3, 0)

Brief ==
  [app |-> IF Instances("App") = {} THEN <<>> ELSE StateOf(TheApp), search |-> world.search, value |-> world.value, selId |-> world.selId,
   shown |-> Rendered(Screen), selected |-> SelSet(Screen),
   grp |-> world.grp, all |-> world.all, reported |-> world.reported, fns |-> world.fns]
====

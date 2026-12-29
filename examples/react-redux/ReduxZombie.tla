------------------------- MODULE ReduxZombie -------------------------
(***************************************************************************)
(* react-redux 9.3.3, src/hooks/useSelector.ts and src/utils/Subscription.ts: *)
(* a child whose selector reads a prop (a "zombie child"):                 *)
(*                                                                         *)
(*   function Item({ id }) {                                               *)
(*     const name = useSelector(s => s.items[id].name);  // throws if gone *)
(*     return <Show id={id} v={name} />;                                   *)
(*   }                                                                     *)
(*                                                                         *)
(* useSelector is useSyncExternalStore(subscription.addNestedSub, ...).    *)
(* When the store changes, each listener runs the getSnapshot of its last  *)
(* committed render (checkIfSnapshotChanged); a throw counts as "changed"  *)
(* and forces a re-render. The store write is `dispatch(remove(1))`.       *)
(*                                                                         *)
(* Mode = "list": Parent also selects (has item 1?) and renders Item(1)    *)
(*   only while it exists. The remove comes from outside React.            *)
(* Mode = "transition": App holds `id` in state. A click does              *)
(*   startTransition(() => setId(2)); dispatch(remove(1)).                 *)
(*                                                                         *)
(* Modelled: the listener set, the committed selector of each listener, a  *)
(* throw in the selector as "changed", the check after subscribing (React's *)
(* updateStoreInstance), lanes (store notification: sync/default, setId:   *)
(* transition), a render that throws. Guarded = TRUE: the selector tolerates *)
(* a missing item (s.items[id]?.name).                                      *)
(* Left out: the order of the listeners (the model notifies all in one     *)
(* batch), connect.                                                         *)
(***************************************************************************)
EXTENDS React, Naturals

CONSTANTS Mode, Guarded

\* h1, h2: does item 1, 2 exist (1 or 0).
World == [h1 |-> 1, h2 |-> 1, picked |-> 0, removed |-> 0]

Has(w, id) == IF id = 1 THEN w.h1 ELSE w.h2

\* getSnapshot of Item, s.items[id].name; 9 stands for the TypeError.
\* getSnapshot of Parent: s.items[1] !== undefined.
Updaters(fn, value, arg) ==
    IF fn = "item" THEN (IF Has(value, arg.id) = 1 THEN arg.id ELSE 9)
    ELSE IF fn = "has1" THEN value.h1
    ELSE value

Snapshot(name, w, props) == Updaters(name, w, props)

App == Element("App", NoProps)

View(type, props, state, w) ==
    IF type = "App" THEN
        IF Mode = "list"
        THEN Output(<<Element("Parent", NoProps)>>, <<>>, {})
        ELSE Output(<<Element("Item", [id |-> state.id])>>, <<>>,
                    IF w.picked = 0 THEN {"pick"} ELSE {})
    ELSE IF type = "Parent" THEN
        Output(<<IF state.has1 = 1 THEN Element("Item", [id |-> 1]) ELSE Hole>>, <<>>, {})
    ELSE IF type = "Item" THEN
        IF ~Guarded /\ state.item = 9
        THEN Throw
        ELSE Output(<<Element("Show", [id |-> props.id, v |-> state.item])>>, <<>>, {})
    ELSE Output(<<>>, <<>>, {})

Hooks(type, props) ==
    IF type = "App" THEN [id |-> 1]
    ELSE IF type = "Parent" THEN WithHooks([none |-> 0], <<UseSyncExternalStore("has1", <<>>)>>)
    ELSE IF type = "Item" THEN WithHooks([none |-> 0], <<UseSyncExternalStore("item", <<>>)>>)
    ELSE [none |-> 0]

Act(type, action, ctx, w) ==
    \* startTransition(() => setId(2)); dispatch(remove(1))
    CASE action = <<"event", "pick">> ->
           Result([w EXCEPT !.h1 = 0, !.picked = 1],
                  <<Transition(Set(ctx.self, "id", 2))>>, <<>>)
      [] OTHER -> Nothing(w)

\* The store changes outside React: dispatch(remove(1)), once.
Changes(w) ==
    IF Mode = "list" /\ w.removed = 0
    THEN {Nothing([w EXCEPT !.h1 = 0, !.removed = 1])}
    ELSE {}

NoCrash == status # "unmounted"

\* At rest an Item shows the store's data for its id.
ShowsStore ==
    Quiescent => \A p \in Instances("Show") : PropsOf(p).v = Updaters("item", world, PropsOf(p))

Small == Bounded(2, 1)

Brief ==
    [screen |-> {<<tree[p].type, tree[p].state>> : p \in DOMAIN tree},
     shows |-> {PropsOf(p) : p \in Instances("Show")},
     status |-> status,
     world |-> world]
====

# cmdk 1.1.1

[cmdk](https://github.com/pacocoursey/cmdk) 1.1.1, commit `fb4ea04e9ec211777fbb39c6104e3c5f2ee107d2`
(tag `v1.1.1`, the npm `latest`; `cmdk/src/index.tsx` is unchanged on `main` since).
Model, repro and commands: [examples/cmdk](../../examples/cmdk/README.md).
Checked with Manyan 0.38.1 (and TLC 1.8.0) and React.tla 0.2.0, against React 18.3.1 and 19.3.1.
Upstream status read on 2026-12-29.

Result: **8 bugs, all reproduced on the published package in real React** (6 medium, 2 low). Seven came
from the model; the eighth (groups are never sorted) was found by reading and is outside the model.

## What was modelled

`cmdk/src/index.tsx`, the `Command` root with `Item`, `Input` and `List` (about 1,090 lines read; the parts
below modelled):

* The store: `state.current` (`search`, `value`, `selectedItemId`, `filtered.items`), `allItems`,
  `allGroups`, `ids`, and `useCmdk`, which is `useSyncExternalStore` over it. `world` holds the store.
* `useScheduleLayoutEffect`: the `Map` from a number to a function, its insertion order, the `setState({})`
  that makes `Command` run its layout effect, `forEach` then `new Map()`. The numbers 1, 2, 3, 4 and 7 are
  modelled with the closure each one holds (`selectFirstItem`, sort and emit, `filterItems` and select
  first when empty, the reselect check of an unmounting item with the `selectedItem` it captured, and
  `selectedItemId`).
* `Item`: `context.item` (mount and unmount, StrictMode replay), `useValue` (the value ref, `data-value`,
  `ids`, the score), whether it renders (`state.search` empty or its score above 0), `aria-selected`
  (`state.value === value.current`), `onPointerMove`. `Item`s whose value is the `textContent` of element
  children.
* The DOM the items leave: whether each item is in it, `aria-selected`, `data-value`, as `getSelectedItem` and
  `getValidItems` read them. Hand-written, with layout effects ([React.tla#98](https://github.com/soasme/React.tla/issues/98)).
* `search` (empty, odd, even; an item matches when its value has the same parity), `ArrowDown` and
  `ArrowUp` with and without `loop`, a controlled `value` with its layout effect and `onValueChange`, a
  parent that adds, removes, replaces (new keys) and renames items, up to six keys and two such changes
  (`MaxOps`), three mounts.
* React 18 and 19, StrictMode on and off, for every invariant of every model.

## Invariants

1. `SomethingSelected` (uncontrolled): while any item is shown, one of them is selected, so Enter does
   something.
2. `ActiveDescendant`: the input's `aria-activedescendant` is the id of the item that is selected.
3. `ControlledShown` (controlled): the item shown as selected has the value the parent holds.
4. `CallbackTold` (uncontrolled): `onValueChange` was told the selected value.
5. `NoGroupLeak`: `allGroups` holds only mounted items.
6. `MatchesShown`: each item that matches the search is shown.

Each invariant fails on the model of the bug it names. Bounds: 3 mounts, 6 keys, 2 changes of the list by the parent,
`Events = {add, addInfer, removeFirst, swap, rename}` (the first run has all five; with one event alone
`SomethingSelected` holds for `removeFirst` and `add`, and fails for `swap` and `rename`). Passes: `CmdkFixed` (6 of 6,
uncontrolled, `loop` on) and `CmdkControlledFixed` (6 of 6, a controlled parent that accepts the value),
React 18 and 19, StrictMode on and off. With the fixes off, `ControlledShown` holds uncontrolled and
`SomethingSelected` and `CallbackTold` hold controlled, as they should.

## Bugs

### 1. Replacing the items leaves nothing selected (medium)

```jsx
<Command shouldFilter={false}>
  <Command.Input />
  <Command.List>{results.map(r => <Command.Item key={r} value={r}>{r}</Command.Item>)}</Command.List>
</Command>
```

Counterexample (`Cmdk.tla`, `SomethingSelected`, `Events = {"swap"}`; 9 states): the menu mounts with items 1 and
2, item 1 selected. The parent replaces the list: items 3 and 4 replace 1 and 2. The cleanup of each removed
item calls `schedule(4, fn)` (`index.tsx:325`), and `fns.current` is a `Map`, so the second call replaces the
first. `fn` asks `selectedItem?.getAttribute('id') === id`, with the selected item and the id captured by
the last cleanup only. The last removed item was not the selected one, so nothing moves the selection.
`state.value` still names item 1, which is gone, and no new item has it. The menu shows items 3 and 4 and
none is selected; Enter does nothing and `aria-activedescendant` is empty, until the user moves the
pointer or presses an arrow. The batch comment on that line ("multiple items could be removed in one pass")
is what the `Map` key breaks. The mount side has the same shape: `schedule(3, ...)` only selects when
`state.value` is empty.

Real React (`repro/cmdk.test.mjs`, tests 1 and 2):

```
not ok 1 - 1: replacing the items leaves one selected
  expected: 1
  actual: 0
ok 2 - 1 control: only the selected item is removed
```

Same on React 18.3.1 and 19.3.1, with and without `STRICT=1`. Severity: **medium** (stuck selection: the
async results of a search with `shouldFilter={false}` show with nothing to press Enter on). Upstream:
**reported**: open issue [#426](https://github.com/pacocoursey/cmdk/issues/426) (this cause), open PR
[#431](https://github.com/pacocoursey/cmdk/pull/431) (a schedule key for each item), closed unmerged
[#432](https://github.com/pacocoursey/cmdk/pull/432) ("repository inactivity"); related open issue
[#280](https://github.com/pacocoursey/cmdk/issues/280) (first item not selected when the list is dynamic) and
open PR [#354](https://github.com/pacocoursey/cmdk/pull/354). Fix in the model (`FixSel`): after items are
added, removed or renamed, select the first one if none is selected.

### 2. Changing the value of the selected item leaves nothing selected (medium)

```jsx
<Command.Item value={name}>{name}</Command.Item>   // `name` changes while this item is selected
```

Counterexample (`SomethingSelected`, `Events = {"rename"}`; 8 states): item 1, selected, gets a new value. `useValue`'s
layout effect puts the new value in `ids` and schedules `sort` and `emit` (number 2, `index.tsx:282`), which
select nothing. `state.value` is the old value, so no item has `aria-selected`. The README says an item whose `textContent` changes needs a stable `value`; here `value` is set, and it is the one that changes.

Real React (tests 3 and 4):

```
not ok 3 - 2: renaming the selected item leaves one selected
  expected: 1
  actual: 0
ok 4 - 2 control: the same render with the value unchanged
```

Same on both versions, with and without `STRICT=1`. Severity: **medium** (stuck selection after a refetch that
renames the rows in place, keyed by index). Upstream: **not reported in this form** (searched: selected, value,
`aria-selected`, async, "stale"); related open [#280](https://github.com/pacocoursey/cmdk/issues/280). Same fix as bug 1.

### 3. A controlled `value` moves without the parent (medium)

```jsx
<Command value={value} onValueChange={v => { if (allowed(v)) setValue(v); }}>
```

Counterexample (`CmdkControlled.tla`, `ControlledShown`; 7 states): the parent holds value 1 and refuses
every change. The pointer moves over item 2. `store.setState('value', ...)` assigns `state.current[key] = value`
(`index.tsx:236`), then, for a controlled `Command`, calls `onValueChange` and returns "instead of updating
state internally" (`:262`). The assignment already happened. The `schedule(7, ...)` queued just before that
emits, so every item re-renders from the store, and item 2 shows as selected while the prop says item 1.
The layout effect on `[value]` does not run again, as the prop did not change.

Real React (tests 5 and 6):

```
not ok 5 - 3: a controlled Command shows the parent's value
    + actual - expected   +   'b'   -   'a'
ok 6 - 3 control: the parent accepts the value
```

Same on both versions. Severity: **medium** (wrong data shown: with a parent that clamps or vetoes, the menu
highlights a row that Enter then selects). Upstream: **not reported**. Fix in the model (`FixCtl`): do not assign
`state.current.value` in controlled mode.

### 4. `onValueChange` is never called when `value` is not passed (medium)

```jsx
<Command onValueChange={v => track(v)}>
```

Counterexample (`Cmdk.tla`, `CallbackTold`; 4 states, no event: the mount itself): the first item is selected
by `selectFirstItem`, and `reported`, the last value given to the callback, is still empty. The callback is called
only inside `if (propsRef.current?.value !== undefined)` (`index.tsx:261-267`). The README says the menu "can be
controlled with the `value` and `onValueChange` props", and the type's comment says it is "called when the selected
item of the menu changes".

Real React (tests 7 and 8):

```
not ok 7 - 4: onValueChange hears of a selection
    + actual - expected   + []   - [ 'b' ]
ok 8 - 4 control: controlled, the same hover calls it
```

Same on both versions. Severity: **medium** (a callback that silently never fires; the documented pair is used
together, so this is a trap more than a crash). Upstream: **not reported**; related closed
[#305](https://github.com/pacocoursey/cmdk/issues/305) ("onValueChange is not firing", closed by its reporter after
adding `value`). Fix in the model (`FixCb`): call it in both modes.

### 5. `aria-activedescendant` is empty at mount and after a search (medium)

Counterexample (`Cmdk.tla`, `ActiveDescendant`; 4 states): the menu mounts, `schedule(3, ...)` calls
`selectFirstItem`, which sets `state.value` and queues `schedule(7, ...)`. Number 7 does
`state.current.selectedItemId = getSelectedItem()?.id` (`index.tsx:251-252`). It runs in the same `forEach`,
before React renders the items with the new `aria-selected`, so it reads the DOM of the previous commit.
`selectedItemId` stays empty. After a keystroke the same happens: `schedule(1, selectFirstItem)` selects the first match
and `selectedItemId` is read before the DOM has it. A pointer move works, because the event renders the items
before the layout effect runs: that is why the problem is easy to miss.

Real React (tests 9, 10 and 11):

```
not ok 9 - 5: aria-activedescendant names the selected item on mount
    + actual - expected   + null   - 'radix-_r_1g_'
not ok 10 - 5: aria-activedescendant names the selected item after a search
ok 11 - 5 control: after the pointer moved, the id is right
```

Same on both versions. Severity: **medium** (a screen reader is not told which row is active). Upstream:
**reported**: open [#413](https://github.com/pacocoursey/cmdk/issues/413) (same cause, names the scheduled
callback that runs before the render) and [#373](https://github.com/pacocoursey/cmdk/issues/373); open fix PRs
[#411](https://github.com/pacocoursey/cmdk/pull/411) and [#429](https://github.com/pacocoursey/cmdk/pull/429).
Fix in the model (`FixDesc`): take the id of the shown item that has `state.value`.

### 6. An item without `value` that mounts during a search never shows (medium)

```jsx
<Command.Item><span>avocado</span></Command.Item>     // no `value`, element children
```

Counterexample (`Cmdk.tla`, `MatchesShown`, `Infer = TRUE`; 12 states): the user has typed a search, and the item mounts
afterwards, for example from an async result. A new item is rendered only when `state.filtered.items.get(id) > 0`
(`index.tsx:682-684`), and its score is set by `useValue`'s layout effect. That effect takes the value from
`part.current.textContent` of the item's own element (`:1028`), which is not in the DOM, since the item has no score yet. It
gets `undefined` and registers nothing (`:282`), so the item stays hidden for as long as it lives: not an
empty row, no row. An item with string children, or with `value`, works, as the control shows.

Real React (tests 12 and 13):

```
not ok 12 - 6: an item that loads during a search is shown
    + actual - expected   + []   - [ 'avocado' ]
ok 13 - 6 control: the same item with a value
```

Same on both versions. Severity: **medium** (a result that matches is missing).
Upstream: **not reported in this form**; related: open [#74](https://github.com/pacocoursey/cmdk/issues/74) (separate
value from text content) and open [#140](https://github.com/pacocoursey/cmdk/issues/140) (implicit `textContent`
filtering is buggy). The README documents the inference from `textContent` but not that it needs the item to be rendered. Fix in the model (`FixInfer`): register the value also when the item is hidden (in practice, require
`value`, or read the text of the children).

### 7. `allGroups` keeps the id of every item that unmounted (low)

Counterexample (`Cmdk.tla`, `NoGroupLeak`; 9 states): an item in a group mounts, then unmounts (a new key, a list
that changes). `item()` adds its id to `allGroups.get(groupId)` (`index.tsx:300`), and its cleanup removes it
from `allItems`, `ids` and `filtered.items` and not from the group (`:319-323`). The group's `Set` grows by one
id for each item that ever mounted in it, for as long as the `Command` lives. Reading `sort()` (`:388`), `scores.get(id)` is
`undefined` for those ids and `Math.max(undefined, max)` is `NaN`; that was not run.

Real React (tests 14 and 15; a spy on `Map.prototype.set` finds the library's internal `Map`):

```
not ok 14 - 7: allGroups holds the mounted items only
    allGroups holds 6 ids for 1 mounted item
ok 15 - 7 control: the same clicks, and no item unmounts
```

Same on both versions. Severity: **low** (a leak that grows with the number of distinct items, for a menu that lives
long and whose results change). Upstream: **not reported** (searched: leak, memory, unmount, group;
the closest, open [#271](https://github.com/pacocoursey/cmdk/pull/271) "fix group sort error", is a different line). Fix in the model (`FixGrp`):
delete the id from the group in the item's cleanup.

### 8. Groups are never sorted by their best item (low; found by reading, not in the model)

`sort()` ranks the groups, then looks each one up with `[data-value="<group[0]>"]` (`index.tsx:418-424`). `group[0]` is the group's `useId()`, and the `data-value` that `useValue` writes is the group's `value` or
`heading`. The lookup finds nothing, so no group moves, and the groups stay in the order the page wrote them,
with a better match in a group below. Items outside groups do sort. The model leaves out the order of the DOM, so
`Cmdk.tla` cannot show this; the repro is the evidence.

Real React (tests 16 and 17):

```
not ok 16 - 8: the group with the best item comes first
ok 17 - 8 control: items outside groups are sorted
```

Same on both versions. Severity: **low** (the order of groups is not the order of the match; no data is lost). Upstream:
**reported**: open PRs [#422](https://github.com/pacocoursey/cmdk/pull/422) ("sort groups by their best matching item")
and [#271](https://github.com/pacocoursey/cmdk/pull/271); closed issue [#255](https://github.com/pacocoursey/cmdk/issues/255)
("Sort groups in addition to items").

## Checked, no bug found

* `Command.Dialog` open, search, close, open again (test 18, a control that passes): Radix unmounts the content
  on close, so the new `Command` has an empty search, the first item selected and no error from the cleanups
  that call `schedule` on a `Command` that unmounts.
* Removing the selected item alone, adding items, pointer selection, `ArrowDown` and `ArrowUp` with and without
  `loop` (the `index + change` arithmetic, with nothing selected): `SomethingSelected` holds for `removeFirst`
  and `add` alone, and the fixed model, with `loop` on, holds.
* StrictMode: the replay of the item's layout effects (`ids.delete` then `context.value` again by `useValue`'s
  effect) leaves the same store. Every invariant gives the same result with StrictMode on and off.
* `useSyncExternalStore` itself: the item and the input re-render from the store with no tearing in the model.

## Not modelled

* The order of the DOM, `sort()`, scrolling, `scrollIntoView`, focus (`document.activeElement` in `setState('value')`).
* Groups beyond one membership set, `forceMount`, disabled items, `keywords`, `shouldFilter` and a custom `filter`,
  the score of `command-score` (only match or not), `Home` and `End`, vim keys, `asChild`, `Loading`, `Empty`.
* A controlled `Command.Input value`: the passive effect that calls `setState('search')` after a render.
* The real order in which React removes the DOM nodes of siblings against their layout cleanups: the model
  removes each item's node at the end of its own cleanups ([React.tla#98](https://github.com/soasme/React.tla/issues/98)).
* A store that does not emit: React.tla tells subscribers at every change of a snapshot, cmdk only at
  `emit()` ([React.tla#97](https://github.com/soasme/React.tla/issues/97)).
* The fixes are checked in the model only; the published package was not patched.

## React.tla gaps filed

* [#97](https://github.com/soasme/React.tla/issues/97) tell `useSyncExternalStore` subscribers only when the store emits.
* [#98](https://github.com/soasme/React.tla/issues/98) let `Do` read the committed DOM (attributes, `textContent`, order).
* [#76](https://github.com/soasme/React.tla/issues/76) (open before this scan) a child cannot name its parent's setter: the model hard-codes
  the root's `self`, and uses a store snapshot to make `Command` render again, for `setState({})`.

## Rerun

```sh
pip install manyan                       # 0.38.0 or later
node tests/models.mjs                    # all models of tlasm.json, the four of cmdk included
cd examples/cmdk
./run.sh Cmdk                            # every invariant, React 18 and 19, StrictMode on and off
./run.sh CmdkControlled                  # ControlledShown is violated
./run.sh CmdkFixed                       # holds
cd repro && npm run install:all && npm test      # real React 18.3.1 and 19.3.1; STRICT=1 for StrictMode
```

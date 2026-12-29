# downshift 9.7.7

[downshift](https://github.com/downshift-js/downshift) 9.7.7, commit
`74966c1b02fe0fa49003189e26bcac5b7617b2d7` (tag `v9.7.7`, the npm `latest`).
Model, repro and commands: [examples/downshift](../../examples/downshift/README.md).
Checked with Manyan 0.38.1 (and TLC 1.8.0) and React.tla 0.2.0, against React 18.3.1 and 19.3.1.

Result: **7 bugs, all reproduced on the published package in real React** (1 high, 2 medium, 4 low).

## What was modelled

`useCombobox` and `useSelect` (`src/hooks/useCombobox`, `src/hooks/useSelect`, `src/hooks/utils`; about
2,000 lines read, the parts below modelled):

* `useA11yMessageStatus` and `setA11yStatus`: the module-level 200 ms debounce for the status message, the
  500 ms debounce that clears it, the `#a11y-status-message` div, the unmount cleanup that cancels and
  removes, `isInitialMount`; up to two comboboxes that a parent mounts and unmounts.
* `useSelect`'s typeahead: the reducer case for a character key, `getItemIndexByCharacterKey` (JavaScript's
  `%`, not TLA+'s), the `keysSoFar` debounce effect, mouse leave, `aria-selected` after the items are
  fetched again.
* `useCombobox`'s `highlightedIndex` over an `items` list that changes, and `useScrollIntoView`'s
  `shouldScrollRef` under keyboard and mouse highlights, with a disabled item.
* `useEnhancedReducer`'s change callback effect and `useControlledReducer`'s effect with
  `previousSelectedItemRef`, with a controlled `selectedItem` that the parent sets from
  `onSelectedItemChange` or from outside; the input follows the selection.
* React 18 and 19, StrictMode on and off, for every model.

## Invariants

1. `NoLostMessage`: a status message that a mounted combobox asked for is not thrown away by another
   combobox mounting or unmounting.
2. `NoStrayDiv`: with no combobox mounted and no timer in flight, the page has no status div.
3. `TypeaheadFindsMatch`: after a character key, if an item starts with the keys typed so far, one of those
   is highlighted.
4. `SelectedItemIsMarked`: with the menu open, the item that was selected reports `aria-selected`.
5. `KeyboardHighlightScrolls`: a highlight that the keyboard moved is scrolled into view.
6. `HighlightIsAnItem`: `highlightedIndex` points at an item that is rendered, so `aria-activedescendant`
   names an element that exists.
7. `NoCrash`: the hook does not call `itemToKey` with `null` (the README's `itemToKey` reads `item.id`).
8. `ParentFollowsPick`: after the user picks an item, the controlled parent holds it.
9. `InputFollowsSelection`: the input shows the selected item unless the user typed since.

Each invariant fails on the model of the bug it names, or on an edited model (a mutation that stops the
controlled effect from dispatching violates 9). Invariants 8 and 9 hold. Bounds, per model: `A11yStatus` 3 mounts, 4 tasks, 3 events; `SelectTypeahead` 1 mount, 3 tasks, 5 events;
`ComboboxHighlight` and `ComboboxControlled` 1 mount, 1 task, 4 events (clicks, keys, mouse moves, parent changes). Runs that pass: every `*Fixed` model and
`ComboboxControlledLenient`, on React 18 and 19, StrictMode on and off. `ComboboxControlled.tla` uses an
action constraint so that an event comes only when React has finished the work of the last one
([React.tla#87](https://github.com/soasme/React.tla/issues/87)); without it, a second click between an
effect's `setSel` and its render makes 8 and 9 fail, because the later update wins, as it should.

## Bugs

### 1. A controlled `selectedItem` that starts as `null` makes the hook call `itemToKey(null)` (high)

```js
const [sel, setSel] = useState(null);
useCombobox({ items, selectedItem: sel, itemToKey: item => item.id,   // the README's itemToKey
              onSelectedItemChange: ({ selectedItem }) => setSel(selectedItem) });
```

Counterexample (`ComboboxControlled.tla`, `NoCrash`; React 18 and 19, StrictMode on and off; 6 states with React 19, StrictMode off): the
user picks item 1. The reducer sets `selectedItem` to item 1, and `state.selectedItem` changes, so the effect
of `useControlledReducer` runs while `props.selectedItem` is still `null` (the parent sets it in the change
callback, one render later). The effect is not the first, so it evaluates `itemToKey(props.selectedItem)`
and `itemToKey(previousSelectedItemRef.current)`, which are `itemToKey(null)`. `item.id` throws in an
effect, and with no error boundary React unmounts the whole tree. With the default `itemToKey` (identity), or
one that accepts `null`, the invariant holds (`ComboboxControlledLenient`).

Real React (`repro/downshift.test.mjs`, tests 1 and 1 control):

```
not ok 1 - a controlled selectedItem that starts as null makes the hook call itemToKey(null)
  error: "picking an item threw: Cannot read properties of null (reading 'id')"
ok 2 - 1 control: itemToKey that accepts null
```

Same on React 18.3.1 and 19.3.1, with and without `STRICT=1`. Severity: **high** (a crash on the first
selection). Mitigating: the type is `itemToKey?: (item: Item | null) => any`, so TypeScript users must
handle `null`; the README's JavaScript example does not. React.tla cannot model an error thrown by an effect
([React.tla#71](https://github.com/soasme/React.tla/issues/71)), so the model records the call with `null`
in `world.crashed`. Upstream: **not reported** (searched `itemToKey` with `null`, `TypeError`, `controlled`).
Fix: skip the comparison when `props.selectedItem` or the previous value is `null`, or document that
`itemToKey` receives `null`.

### 2. One hook instance's cleanup cancels another instance's status message (medium)

```js
const updateA11yStatus = debounce((status, document) => setStatus(status, document), 200); // module level
useEffect(() => () => { updateA11yStatus.cancel(); cleanupStatusDiv(document) }, [document])
```

Counterexample (`A11yStatus.tla`, `NoLostMessage`; 12 states): comboboxes A and B are mounted. The user opens
A, which asks for "A open", due in 200 ms. B unmounts before that: its cleanup calls
`updateA11yStatus.cancel()`, and the timer that A started never fires. A's message is never announced. The
same happens when a combobox mounts under `<StrictMode>`: React runs the cleanup of the new instance
at mount, which cancels the message that another instance has pending (development only).

Real React (tests 2, 2 control, 3):

```
not ok 3 - unmounting combobox B throws away the status message that combobox A asked for
    + actual - expected   + undefined   - 'A open'
ok 4 - 2 control: B stays mounted
not ok 5 - mounting combobox B inside <StrictMode> throws away the message of A (development only)   [STRICT=1]
```

Severity: **medium** (a lost update: a screen-reader user hears nothing for the change, with a page that
has two dropdowns and one of them goes away, for example a row that is removed). Upstream: **not reported
in this form**. Related, open: [downshift#1693](https://github.com/downshift-js/downshift/pull/1693)
(an empty status message cancels another hook's pending message; same shared debounce, different trigger),
closed [#1322](https://github.com/downshift-js/downshift/issues/1322) (cleanup on unmount, the change that
added the `cancel()`). Fix (`A11yStatusFixed.tla`): cancel only when the pending message is this
instance's, or keep the debounce in a ref per instance.

### 3. The 500 ms clear timer builds the status div again after the last combobox unmounted (low)

Counterexample (`A11yStatus.tla`, `NoStrayDiv`; 11 states): a combobox opens and its message is announced
(the status div is created, a 500 ms clear is pending). The combobox unmounts: the cleanup removes the div
but does not cancel the clear timer. When the timer fires, `cleanupStatus` calls `getStatusDiv`, which creates
the div when it is missing, so an empty `role="status"` element is left in `<body>`.

Real React (test 4):

```
not ok 6 - a status div is left in the page after the only combobox unmounted
    + actual - expected   + HTMLDivElement {...}   - null        (700 ms after the unmount)
ok 7 - 4 control: the clear timer has run before the unmount
```

Severity: **low** (one empty live region per page; the next combobox reuses it). Upstream: **not reported**;
related, closed [#769](https://github.com/downshift-js/downshift/issues/769) (the div remained after unmount,
which is what `cleanupStatusDiv` fixed). Fix: also cancel the `cleanupStatus` debounce, or make it not create
the div.

### 4. `useSelect` marks the selected option by identity, not by `itemToKey` (medium)

```js
'aria-selected': item === selectedItem      // getItemProps in useSelect/index.ts
```

Counterexample (`SelectTypeahead.tla`, `SelectedItemIsMarked`; 11 states): an item is selected, then the items
are fetched again (new objects, the same ids), and the menu is opened. The reducer finds the item to highlight
with `itemToKey`, so the right option is highlighted, but no option has `aria-selected="true"`.

Real React (test 5):

```
not ok 8 - after the items are fetched again, the selected option is not aria-selected
    + 'false'   - 'true'
ok 9 - 5 control: the items are the objects that were selected from
```

Severity: **medium** (wrong data shown to assistive technology: no option is reported selected; a sighted
user sees nothing different). Upstream: open fix
[downshift#1728](https://github.com/downshift-js/downshift/pull/1728) (`useSelect`: use itemToKey for
option selection state). `useCombobox` got `aria-selected` for the selected item in the merged
[#1736](https://github.com/downshift-js/downshift/pull/1736), which is not in 9.7.7.

### 5. Typeahead cannot find the last item when nothing is highlighted (low)

```js
const offsetIndex = (index + highlightedIndex + (keysSoFar.length < 2 ? 1 : 0)) % items.length
const item = items[offsetIndex]    // undefined when offsetIndex is -1: JavaScript's % keeps the sign
```

Counterexample (`SelectTypeahead.tla`, `TypeaheadFindsMatch`; items Avocado, Cherry, Banana; 11 states): the
menu is open; "b" highlights Banana (index 2); the mouse leaves the menu (`highlightedIndex` -1); within 500 ms
the user types "a", so `keysSoFar` is "ba" (length 2, no `+ 1`). The offsets are -1, 0, 1: the last item is
never looked at, and `highlightedIndex` stays -1 although Banana starts with "ba".

Real React (test 6): `'-1' !== '2'` after "b", mouse leave, "a"; the control (no mouse leave) gives `'2'`.
Severity: **low** (a 500 ms window after a mouse leave, and only for the last item). Upstream: **not reported**
(open [#1729](https://github.com/downshift-js/downshift/pull/1729) and [#1703](https://github.com/downshift-js/downshift/pull/1703)
are about other typeahead keys). Fix (`SelectTypeaheadFixed.tla`): normalise a negative `highlightedIndex`
before the loop.

### 6. A mouse move over a disabled item blocks the next keyboard scroll (low)

Counterexample (`ComboboxHighlight.tla`, `KeyboardHighlightScrolls`; 6 states): the menu is open with nothing
highlighted. The mouse moves over a disabled item: the handler calls `preventScroll()`
(`shouldScrollRef.current = false`) and dispatches `ItemMouseMove`, which keeps `highlightedIndex` at -1. The
layout effect depends on `[highlightedIndex]` and does not run, so the flag is not reset. The next ArrowDown
highlights an item and the effect, finding the flag false, skips the scroll.

Real React (test 7): `scrollIntoView` calls `[]` instead of `['a']`; the control without the mouse move
gives `['a']`. The same happens when the highlight moves from an item to -1 (the effect returns early).
Severity: **low** (one missed scroll; the highlighted item may be out of view). Upstream: open fix
[downshift#1731](https://github.com/downshift-js/downshift/pull/1731).

### 7. `highlightedIndex` outlives its item when `items` shrinks (low)

Counterexample (`ComboboxHighlight.tla`, `HighlightIsAnItem`; 6 states): the menu is open with three items
and item 2 is highlighted. The parent passes a list of one item (a search that finished). `highlightedIndex`
is an index and no action changes it, so it stays 2: `aria-activedescendant` names `...-item-2`, an element
that no longer exists, until the next key.

Real React (test 8): `aria-activedescendant="downshift-_r_e_-item-3" matches no element` after four ArrowDown
presses and a shrink to one item; the control (highlight on the one item that stays) passes.
Severity: **low** (a dangling reference for a screen reader until the next key; Enter then selects nothing).
Upstream: **not reported** for the attribute. Related, merged after 9.7.7:
[downshift#1724](https://github.com/downshift-js/downshift/pull/1724) (an Enter, Alt+ArrowUp or Tab with
the stale index overwrote `selectedItem` with `undefined`), which fixes a consequence of the same stale
index. Fix (`ComboboxHighlightFixed.tla`): clamp or reset `highlightedIndex` when `items` changes.

## Checked and found no bug

* `useEnhancedReducer`'s change callbacks and `useControlledReducer`'s effect, with a controlled
  `selectedItem` that the user and the parent both change (`ParentFollowsPick`, `InputFollowsSelection`):
  hold when each event comes after React finished the last one.
* `useSelect`'s `keysSoFar` timer (a debounce per instance, cancelled on unmount, re-armed when `inputValue`
  changes): no lost or stale clear in the model.
* `useMouseAndTouchTracker`'s listeners: added and removed in one effect with the same function objects (read,
  not modelled; React.tla has no window events, see [React.tla#40](https://github.com/soasme/React.tla/issues/40)).

## Not modelled

* `useMultipleSelection`, `useTagGroup`, and the `Downshift` render-prop component.
* The DOM: focus, blur by tab change (`relatedTarget`), `mousedown`/`mouseup` on `window`
  (`useMouseAndTouchTracker`), the touch events, `scrollIntoView` itself, id generation (`useId`).
* `stateReducer`, `onStateChange`, `onInputValueChange` and the other change callbacks; `isOpen` and
  `highlightedIndex` as controlled props; a parent that refuses a change.
* `getA11yStatusMessage` text beyond `isOpen`; the second `document` (`environment`).
* Errors thrown by an effect: the crash of bug 1 is a flag in `world`
  ([React.tla#71](https://github.com/soasme/React.tla/issues/71)).

## React.tla gaps filed

* [#85](https://github.com/soasme/React.tla/issues/85) `Cancel` cannot reach a Task another instance
  started (a module-level timer); the model uses a generation counter in `world`.
* [#86](https://github.com/soasme/React.tla/issues/86) `Render` cannot read a ref, so the `isInitialMount`
  idiom is modelled with a flag in `world` and a fixed effect order.
* [#87](https://github.com/soasme/React.tla/issues/87) no option to offer events only when React is idle;
  the controlled model uses an action constraint.

## Rerun

```sh
pip install manyan                       # 0.38.0 or later
node tests/models.mjs                    # all models of tlasm.json, the eight of downshift included
cd examples/downshift
./run.sh A11yStatus                      # every invariant, React 18 and 19, StrictMode on and off
./run.sh A11yStatus Fixed=TRUE           # holds
cd repro && npm run install:all && npm test      # real React 18.3.1 and 19.3.1; STRICT=1 for StrictMode
```

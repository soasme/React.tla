# downshift 9.7.7 under React.tla

Models and real-React repros for `useCombobox` and `useSelect` of
[downshift](https://github.com/downshift-js/downshift) 9.7.7 (tag `v9.7.7`, commit
`74966c1b02fe0fa49003189e26bcac5b7617b2d7`, the npm `latest`). No code of the project is
copied here, only short quotes in the comments. The write-up is
[docs/bugs-found/downshift.md](../../docs/bugs-found/downshift.md).

| model | what it holds | `.cfg` as committed |
|---|---|---|
| `A11yStatus.tla` | `useA11yMessageStatus`: the two module-level debounces (200 ms status, 500 ms clear), the status div, up to two comboboxes mounted and unmounted | violated (2 of 2 invariants) |
| `A11yStatusFixed.tla` | the same with a cleanup that cancels only its own message | holds |
| `SelectTypeahead.tla` | `useSelect`: typeahead (`keysSoFar`, its 500 ms timer, `getItemIndexByCharacterKey`), `aria-selected` of an item after the items are fetched again | violated (2 of 2) |
| `SelectTypeaheadFixed.tla` | the same with a search that never has a negative index and a comparison by key | holds |
| `ComboboxHighlight.tla` | `useCombobox`: `highlightedIndex` when `items` shrinks, `useScrollIntoView`'s `shouldScrollRef` under mouse moves | violated (2 of 2) |
| `ComboboxHighlightFixed.tla` | the same with the flag reset and the index clamped | holds |
| `ComboboxControlled.tla` | `useCombobox` with a controlled `selectedItem`: `useEnhancedReducer`'s change callbacks, `useControlledReducer`'s effect and `previousSelectedItemRef` | violated (1 of 3: `NoCrash`) |
| `ComboboxControlledLenient.tla` | the same with an `itemToKey` that accepts `null` | holds (3 of 3) |

The `*Fixed` and `*Lenient` files only extend the model and set a constant in their `.cfg`.

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 or later (`pip install manyan`
works). From the repository root this checks every model of `tlasm.json`, these included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see one counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE A11yStatus.tla
```

`run.sh` checks each invariant of a model on its own under React 18 and 19, with StrictMode on and
off, and prints one line for each. A constant of the `.cfg` can be given as `Name=Value`:

```sh
./run.sh A11yStatus
./run.sh A11yStatus Fixed=TRUE
./run.sh ComboboxControlled StrictKey=FALSE
```

Exit status 12 of Manyan is a violated invariant, 0 is a pass.

## Run the repros

The tests import the published `downshift@9.7.7` from npm, with jsdom, on React 18.3.1 and 19.3.1.
A test fails when the library breaks its invariant, so the seven that reproduce a bug are expected to
fail, and the controls to pass.

```sh
cd repro
npm run install:all      # npm ci in react-18.3.1 and react-19.3.1
npm test                 # React 18.3.1, then 19.3.1
npm run test:19          # one of them
STRICT=1 npm run test:19 # inside <StrictMode>
```

Expected: tests 1, 2, 4, 5, 6, 7 and 8 `not ok` on both versions, with and without `STRICT=1`; test 3
`not ok` with `STRICT=1` and skipped without; every `control` `ok`. The run takes about 7 seconds for each React version.

# usehooks-ts 3.1.1 under React.tla

Models and real-React repros for `useDebounceCallback`, `useEventListener`,
`useLocalStorage`, `useInterval` and `useTimeout` of
[usehooks-ts](https://github.com/juliencrn/usehooks-ts) 3.1.1 (tag
`usehooks-ts@3.1.1`, commit `61949134144d3690fe9f521260a16c779a6d3797`). No code of
the project is copied here. The write-up is
[docs/bugs-found/usehooks-ts.md](../../docs/bugs-found/usehooks-ts.md).

| model | hook | `.cfg` as committed |
|---|---|---|
| `UseDebounceCallback.tla` | `useDebounceCallback` | violated (3 invariants) |
| `UseDebounceCallbackFixed.tla` | the same with the fix | holds |
| `UseEventListener.tla` | `useEventListener` with a ref | violated (2 invariants) |
| `UseEventListenerFixed.tla` | the same with the fix | holds |
| `UseLocalStorage.tla` | `useLocalStorage`, key changes, another tab | violated (1 of 2) |
| `UseIntervalTimeout.tla` | `useInterval`, `useTimeout` | holds (6 invariants) |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install
manyan` also works). From the repository root, this checks every model of
`tlasm.json`, these included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see one counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseDebounceCallback.tla
```

`run.sh` checks each invariant on its own under React 18 and 19, with StrictMode
on and off, and prints one line for each:

```sh
./run.sh UseDebounceCallback                  # the code as written
./run.sh UseDebounceCallback Fixed=TRUE       # with the fix
./run.sh UseEventListener Fixed=FALSE StartOpen=TRUE
./run.sh UseLocalStorage
./run.sh UseIntervalTimeout
```

A constant of the `.cfg` can be given as `Name=Value`. Exit status 12 of Manyan is a
violated invariant, 0 is a pass.

## Run the repros

The tests import the published `usehooks-ts@3.1.1` from npm, with jsdom, on
React 18.3.1 and 19.3.1. A test fails when the hook breaks its invariant, so
the six that reproduce a bug are expected to fail, and the three controls
(`useInterval`, `useTimeout`) to pass.

```sh
cd repro
npm run install:all      # or npm ci in react-18.3.1 and react-19.3.1
npm test                 # React 18.3.1, then 19.3.1
npm run test:19          # one of them
STRICT=1 npm run test:19 # inside <StrictMode>
```

Expected, on each React version, with and without `STRICT=1`: tests 1 to 6
`not ok`, 7 to 9 `ok`.

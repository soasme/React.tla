# sonner 2.0.8 under React.tla

Model and real-React repros for the toast store, `<Toaster>` and `<Toast>` of
[sonner](https://github.com/emilkowalski/sonner) 2.0.8 (tag `v2.0.8`, commit
`6739aca5f668a33a4fd1d2fd9f758dff95c57466`). No code of the project is copied
here. The write-up is [docs/bugs-found/sonner.md](../../docs/bugs-found/sonner.md).

| file | what it is |
|---|---|
| `Sonner.tla`, `Sonner.cfg` | the model; the `.cfg` as committed finds a violation in a second |
| `SonnerHolds.tla`, `SonnerHolds.cfg` | the same model under bounds where three invariants hold |
| `run.sh` | checks each invariant on its own, React 18 and 19, StrictMode on and off |
| `scenarios.sh` | the seven scenarios of the write-up, with their bounds |
| `repro/` | the repro tests, on the published `sonner@2.0.8` and real React 18.3.1 and 19.3.1 |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install
manyan` also works). From the repository root, this checks every model of
`tlasm.json`, these two included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see a counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE Sonner.tla
```

The constants of the `.cfg` that change what is checked:

| constant | meaning |
|---|---|
| `Ids` | the toast ids the app uses: `{1}` (no duration), `{2}` (the default duration) or `{1, 2}` |
| `MaxOps` | how many times the app calls `toast()` and `toast.dismiss()` |
| `FrameGap` | `TRUE`: the Toaster's own `requestAnimationFrame` after a `dismiss(id)` is a later frame than the store's |
| `CloseButton`, `Pointer`, `DismissAll` | the user may click a close button; the user may hover, press, focus and use the hotkey; the app may call `toast.dismiss()` |
| `FramesWait` | a frame callback does not overtake a `setTimeout(0)` that is due |
| `MaxMounts`, `MaxTasks` | the bound of `Bounded` |

`run.sh` checks each invariant on its own under React 18 and 19, with StrictMode on
and off, and prints one line for each. `scenarios.sh` runs it for each scenario of
the write-up:

```sh
./scenarios.sh                  # all seven, about 30 minutes
./scenarios.sh frames           # one: frames dismissall dismiss auto close hotkey press
./run.sh SonnerHolds            # the invariants that hold, under the four combinations
./run.sh SonnerHolds MaxOps=3   # a larger bound, about 2 minutes each
```

Exit status 12 of Manyan is a violated invariant, 0 is a pass.

## Run the repros

The tests import the published `sonner@2.0.8` from npm, with jsdom, on React
18.3.1 and 19.3.1. Time is real: toasts live 300 ms and sonner's own exit
animation is 200 ms. Test 1a drives the animation frames by hand, to put two
frames in an order the model found. A test fails when sonner breaks its
invariant, so the eight that reproduce a bug are expected to fail, and the four
controls to pass.

```sh
cd repro
npm run install:all       # or npm ci in react-18.3.1 and react-19.3.1
npm test                  # React 18.3.1, then 19.3.1
npm run test:19           # one of them
STRICT=1 npm run test:19  # inside <StrictMode>
```

Expected, on each React version, with and without `STRICT=1`: tests 1a to 6 `not
ok`, the four controls `ok`.

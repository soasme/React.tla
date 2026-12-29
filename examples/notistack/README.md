# notistack 3.0.2 under React.tla

Model and real-React repros for `<SnackbarProvider>`, `<SnackbarItem>` and `<Snackbar>` of
[notistack](https://github.com/iamhosseindhv/notistack) 3.0.2 (tag `v3.0.2`, commit
`39724d1a724e3f2f09eb84797f43402a19080529`, the latest release). No code of the project is copied
here, only short quotes in the comments. The write-up is
[docs/bugs-found/notistack.md](../../docs/bugs-found/notistack.md).

| file | what it is |
|---|---|
| `Notistack.tla` | the model: the provider's `[snacks, queue]` and its reducers, one item per snack with its Slide and Collapse transitions, the autoHide timer with pause and resume, the app's calls |
| `NotistackQueue.tla`, `NotistackQueue.cfg` | the model with the code as written; the `.cfg` as committed finds a violation in a second |
| `NotistackFixed.tla`, `NotistackFixed.cfg` | the same model with the changes of the write-up (`Fixes`); holds |
| `run.sh` | checks each invariant on its own, React 18 and 19, StrictMode on and off |
| `scenarios.sh` | the scenarios of the write-up, with their bounds |
| `repro/` | the repro tests, on the published `notistack@3.0.2` and real React 18.3.1 and 19.3.1 |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 or later (`pip install manyan`
works). From the repository root, this checks every model of `tlasm.json`, these two included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see a counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE NotistackQueue.tla
```

The constants of the `.cfg` that change what is checked:

| constant | meaning |
|---|---|
| `Keys` | the keys the app passes to `enqueueSnackbar`; `"0"` stands for the number 0 |
| `MaxSnack`, `MaxOps` | `maxSnack` of the provider; how many times the app calls `enqueueSnackbar` and `closeSnackbar` |
| `Distinct`, `Prevent`, `PersistKeys` | each key at most once; `preventDuplicate` on the provider; keys enqueued with `persist: true` |
| `AutoHide` | the provider has an `autoHideDuration` (a timer for each snack that is not persistent) |
| `CloseKey`, `CloseAll`, `CanUnmount` | the app may call `closeSnackbar(key)`, `closeSnackbar()`, and unmount the provider |
| `Pointer`, `WinFocus`, `MaxUi` | the user may hover and leave a snack; the window may lose and gain focus; how many such events |
| `Fixes` | which changes of the write-up are on: `exit`, `key0`, `once`, `timer`, `all`, `prevent`, `unmount` |
| `MaxMounts`, `MaxTasks` | the bound of `Bounded` |

`run.sh` checks each invariant on its own under React 18 and 19, with StrictMode on and
off, and prints one line for each. `scenarios.sh` runs it for each scenario of the write-up:

```sh
./scenarios.sh                              # all scenarios, about 2 minutes
./scenarios.sh keyreuse timer               # some of them: keyreuse queuekey prevent key0 twice closeall timer unmount persist
MODEL=NotistackFixed ./scenarios.sh         # the same with the changes on: every line holds
./run.sh NotistackQueue 'Keys={"a"}' MaxOps=3   # one model with constants changed
```

Exit status 12 of Manyan is a violated invariant, 0 is a pass.

## Run the repros

The tests import the published `notistack@3.0.2` from npm, with jsdom, on React 18.3.1 and
19.3.1. Time is real: transitions last 20 ms, and notistack's own Collapse adds 300 ms before a
closed snackbar leaves the provider's state. A test fails when notistack breaks its invariant, so the
twelve that reproduce a bug (thirteen with `STRICT=1`) are expected to fail, and the five controls to pass.

```sh
cd repro
npm run install:all       # npm ci in react-18.3.1 and react-19.3.1
npm test                  # React 18.3.1, then 19.3.1
npm run test:19           # one of them
STRICT=1 npm run test:19  # inside <StrictMode>
```

Expected, on each React version: tests `bug 1a` to `bug 7` `not ok` (twelve), `bug 8` `not ok` only with
`STRICT=1`, the five controls `ok`. A test of the timer (`bug 6`) or of a wait of a second depends on
the machine not being slower than a few tens of milliseconds.

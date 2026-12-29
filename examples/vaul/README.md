# vaul 1.1.2 under React.tla

Model and real-React repros for the `Drawer.Root` and `Drawer.NestedRoot` of
[vaul](https://github.com/emilkowalski/vaul) 1.1.2 (tag `v1.1.2`, commit
`73d06cdd3fd990bf4b83214cfe240c246908af0d`). No code of the project is copied here.
The write-up is [docs/bugs-found/vaul.md](../../docs/bugs-found/vaul.md).

| file | what it is |
|---|---|
| `DrawerRoot.tla/.cfg` | `Root` with `useControllableState`, `usePositionFixed`, the timers of `closeDrawer` and `onChange`; controlled or not, one or two drawers, nested or not. Seven invariants. As committed (uncontrolled, one drawer) it is violated. `Fixed = TRUE` is the change the write-up describes. |
| `run.sh` | Runs each invariant on each setup, on React 18 and 19, StrictMode on and off, as the library is and with the fix: 196 runs, and checks every exit code. |
| `repro.test.mjs` | The bugs in real React with vaul 1.1.2 from npm, in jsdom. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 20+, Java for Manyan, Manyan 0.38.0 (`pip install manyan==0.38.0`), and network access.

```sh
cd examples/vaul
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
./run.sh                                           # the model checks, about 4 minutes
manyan -noGenerateSpecTE DrawerRoot.tla            # one counterexample, exit status 12
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`npm test` fails 18 of 28 tests on React 18.3.1 and on 19.3.1, with and without
StrictMode; the 10 controls pass. To run one invariant on one setup by hand, copy
`DrawerRoot.cfg`, set `Controlled`, `Drawers`, `Nested`, `Fixed`, and keep one
`INVARIANT` line.

From the repository root, `node tests/models.mjs` checks `DrawerRoot.tla` with the other models
of `tlasm.json`.

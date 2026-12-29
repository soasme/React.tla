# valtio 2.3.2 under React.tla

Models and real-React repros for [valtio](https://github.com/pmndrs/valtio) v2.3.2
(sha `15c64d4d7a7a9bd55d750fa6a317b440978a2b25`). The findings are in
[docs/bugs-found/valtio.md](../../docs/bugs-found/valtio.md).

| file | what it is |
|---|---|
| `ValtioSnapshot.tla/.cfg` | `useSnapshot` over `subscribe`: subscribe effect, `callback()`, the `isChanged` shortcut, `lastSnapshot`, batched and sync notification, StrictMode, unmount. `Thrower=TRUE` adds a sync listener that throws. |
| `ValtioSnapCache.tla/.cfg` | `snapshot()` and its per-version cache, with a getter that throws. Violated; `Fixed = TRUE` passes. |
| `run.sh` | Runs the models on React 18 and 19, StrictMode on and off (36 runs), and checks the exit codes. |
| `repro.test.mjs` | The bugs in real React with valtio 2.3.2 from npm. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 20+, Manyan 0.38.0 (`pip install manyan`), and network access.

```sh
cd examples/valtio
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
./run.sh                                            # model checks
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`manyan -noGenerateSpecTE ValtioSnapCache.tla` exits 12 and prints the counterexample.
`npm test` fails 10 of 18 tests on React 18.3.1 and on 19.3.1; the 8 controls pass.

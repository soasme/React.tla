# jotai 3.1.1 under React.tla

Models and real-React repros for [jotai](https://github.com/pmndrs/jotai) v3.1.1
(sha `438018aa697910860849257e12ee58f4e3a973df`). The findings are in
[docs/bugs-found/jotai.md](../../docs/bugs-found/jotai.md).

| file | what it is |
|---|---|
| `JotaiAtomValue.tla/.cfg` | `useAtomValueRaw` for a plain atom value: reducer, subscribe effect, `forceRerender`. No violation. |
| `JotaiSuspense.tla/.cfg` | `useAtomValue` on promise atoms: the continuable-promise cache across two stores. Violated; `Fixed = TRUE` passes. |
| `run.sh` | Runs both on React 18 and 19, StrictMode on and off, and checks the exit codes. |
| `repro.test.mjs` | The bug in real React with jotai from npm. Its bug tests fail on purpose. |
| `checked.test.mjs` | Scenarios that pass: no bug found there. |

## Run

Needs Node 20+, Manyan 0.38.0 (`pip install manyan`), and network access.

```sh
cd examples/jotai
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
./run.sh                                            # model checks, 16 runs
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`manyan -noGenerateSpecTE JotaiSuspense.tla` exits 12 and prints the
counterexample. `npm test` exits 1 with `fallback1,fallback2` where the
tests expect store 2's value, on both React 18.3.1 and 19.3.1.
Use `node --test checked.test.mjs` for the passing scenarios.

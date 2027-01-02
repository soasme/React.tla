# react-redux 9.3.3 under React.tla

Models and real-React repros for [react-redux](https://github.com/reduxjs/react-redux) v9.3.3
(sha `9b118e65713b308298c2fe2b21712893fed1ec5c`). The findings are in
[docs/bugs-found/react-redux.md](../../docs/bugs-found/react-redux.md).

| file | what it is |
|---|---|
| `ReduxSelector.tla/.cfg` | `useSelector`'s `select` with `cache.value` and an `equalityFn`; the selector or the Provider's store changes. Violated (`Eq = "size"`). |
| `ReduxSelectorFixed.tla/.cfg` | The same with the fix (`Keep = TRUE`). Holds. |
| `ReduxSubscription.tla/.cfg` | Provider's root `Subscription` (layout effect, `trySubscribe`, `notifyNestedSubs`, `previousState`) and `addNestedSub` from `useSelector`, with `useSyncExternalStore` written out; store swap, mount and unmount, dispatches in effects. Holds. |
| `ReduxZombie.tla/.cfg` | A child whose selector reads a prop. `Mode = "list"`: a parent that selects too. Holds. `Mode = "transition"`: a transition beside the removal. Holds: the render after the error includes the transition. |
| `run.sh` | Runs the models on React 18 and 19, StrictMode on and off (36 runs), and checks the exit codes. `./run.sh ReduxSelector` runs one model. |
| `repro.test.mjs` | The bug and the controls in real React with react-redux 9.3.3 from npm. The bug tests fail on purpose. |

## Run

Needs Node 20+, Manyan (`pip install manyan`; 0.38.0 and 0.38.1 give the same results), and network access.

```sh
cd examples/react-redux
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
./run.sh                                            # model checks
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`manyan -noGenerateSpecTE ReduxSelector.tla` exits 12 and prints the counterexample.
`npm test` fails 4 of 20 tests (bug 1a and 1b, StrictMode on and off) on React 18.3.1 and on 19.3.1;
the other 16 pass.

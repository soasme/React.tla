# zustand 5.1.1

Models of [zustand](https://github.com/pmndrs/zustand) v5.1.1 (`599b8d288c51ce2b395bbeb27f2f6f53bef2fbc9`), and tests that replay the counterexamples against the published package in real React 18 and 19. The write-up is [docs/bugs-found/zustand.md](../../docs/bugs-found/zustand.md).

| file | what it is |
|---|---|
| `ZustandStore.tla`, `.cfg` | `createStore` + `useStore` (`useSyncExternalStore`). Passes. |
| `ZustandPersist.tla`, `.cfg` | `persist` with an async storage and `skipHydration`: a click before hydration ends. Fails. |
| `ZustandPersistClear.tla`, `.cfg` | The same module with `Clear = TRUE`: `clearStorage()` during hydration. Fails. |
| `ZustandPersistFixed.tla`, `.cfg` | The same module with `Fixed = TRUE`. Passes. |
| `repro/persist.test.mjs` | The real-React replay. |
| `repro/react-18.3.1`, `repro/react-19.3.1` | `package.json` and lock file of each React version, with zustand 5.1.1 and jsdom. |

## Run the models

From the repository root, with Manyan 0.38.0 (`pip install manyan`):

```sh
cd examples/zustand
for m in ZustandStore ZustandPersist ZustandPersistClear ZustandPersistFixed; do
  manyan -DTLA-Library=../../modules -noGenerateSpecTE $m.tla 2>&1 | grep -E '^Error: Inv|No error'
done
```

Expected: no error, `ScreenIsSaved` violated (React 19; `UntouchedFieldSurvives` under 18), `NotStuckLoading` violated, no error. The `.cfg` files set `ReactMajor = 19` and `StrictMode = TRUE`; edit those two lines for the other three combinations (the result is the same in all four). `node tests/models.mjs` at the root runs all four under Manyan, and with `--tlc` under TLC.

## Run the real-React replay

```sh
cd examples/zustand/repro
for v in 18.3.1 19.3.1; do
  (cd react-$v && npm ci && node --test --test-force-exit --test-timeout=20000 ../persist.test.mjs)
done
```

Test 1 is a control and passes. Tests 2 to 4 each assert what must hold, so a failing test is a reproduced bug. The tests load `react`, `zustand` and `jsdom` from the directory they run in.

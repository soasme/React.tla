# @dnd-kit/core 6.3.1 under React.tla

Model and real-React repros for the drag lifecycle of `DndContext` in
[dnd-kit](https://github.com/clauderic/dnd-kit): `@dnd-kit/core` 6.3.1 (tag
`@dnd-kit/core@6.3.1`, commit `e9215e820798459ae036896fce7fd9a6fe855772`)
and `@dnd-kit/sortable` 10.0.0, the latest releases on npm. No code of the
project is copied here. The write-up is
[docs/bugs-found/dnd-kit.md](../../docs/bugs-found/dnd-kit.md).

| file | what it is |
|---|---|
| `Dnd.tla/.cfg` | `DndContext` with the pointer sensor (optional delay constraint) and the keyboard sensor, `cancelDrop`, the measuring queue of `useDroppableMeasuring`, and the unmount. Seven invariants. As committed (`Fixed = FALSE`) `NoMeasuringAtRest` is violated; `Fixed = TRUE` is the change the write-up describes. |
| `check.sh` | Runs each invariant on React 18 and 19, StrictMode on and off, as the library is and with the fixes, and checks every exit code. |
| `repro.test.mjs` | The bugs in real React with the packages from npm, in jsdom. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 20+, Java for Manyan, Manyan 0.38.x (`pip install manyan`), and network access.

```sh
cd examples/dnd-kit
FAST=1 ./check.sh                      # the model checks without the fixes, a few seconds each
./check.sh                             # also the runs with the fixes, minutes each
manyan -DTLA-Library=../../modules -noGenerateSpecTE Dnd.tla   # one counterexample, exit status 12
npm install
for v in 18 19; do npm run react:$v && STRICT=0 npm test && STRICT=1 npm test; done
```

`npm test` fails 9 of 13 tests on React 18.3.1 and on 19.3.1, with and without
StrictMode (`STRICT=1`); the 4 controls pass. To run one invariant by hand, copy
`Dnd.cfg`, set `Fixed`, `Delay`, `Cancelable`, `MaxSensors`, `MaxToggles`, and keep one
`INVARIANT` line.

From the repository root, `node tests/models.mjs` checks `Dnd.tla` with the other models
of `tlasm.json`.

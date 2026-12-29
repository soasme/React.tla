# AnimatePresence of Motion 15.0.3 under React.tla

Model and real-React repros for `AnimatePresence`, `PresenceChild` and `usePresence` of
[Motion](https://github.com/motiondivision/motion) (package `framer-motion` 15.0.3, tag `v15.0.3`,
commit `98447b3b9c455f06ab9d3fbe3694f6ba55b2adeb`). No code of the project is copied here.
The write-up is [docs/bugs-found/motion-animatepresence.md](../../docs/bugs-found/motion-animatepresence.md).

| file | what it is |
|---|---|
| `AnimatePresence.tla/.cfg` | `AnimatePresence` (a class here, see the header of the file), `PresenceChild`, and a child that uses `usePresence`, with two keyed children that a parent adds and removes. Six invariants. As committed (the child follows the `usePresence` JSDoc: a timer, no `clearTimeout`) it is violated. |
| `AnimatePresenceLayout.tla/.cfg` | The same, with a child that calls `safeToRemove` in a layout effect. Violated. |
| `AnimatePresenceFixed.tla/.cfg`, `AnimatePresenceFixedLayout.tla/.cfg` | `Fixed = TRUE`, the three changes the write-up describes. No violation. |
| `run.mjs` | Runs each invariant on each setup (mode `sync` or `wait`, the child clears its timer or not, layout effect or not, a child without `usePresence`, fixed or not), on React 18 and 19, StrictMode on and off: 336 runs, and checks every exit status. |
| `repro.test.mjs` | The bugs in real React with framer-motion 15.0.3 from npm, in jsdom. The exit "animation" of a child is a timer that the test fires by hand. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 20+, Java for Manyan, Manyan 0.38.0 (`pip install manyan==0.38.0`), and network access.

```sh
cd examples/motion-animatepresence
node run.mjs                                   # the model checks, about 4 minutes (uses ../../modules)
manyan -DTLA-Library=../../modules -noGenerateSpecTE AnimatePresence.tla   # one counterexample, exit status 12
node run.mjs --one 'CleanupAnim=TRUE' NoEarlyExitComplete                  # one invariant on one setup
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`npm test` fails 6 of 12 tests on React 18.3.1 and on 19.3.1 (3 bugs, StrictMode on and off); the 6
controls pass. To run another setup by hand, copy `AnimatePresence.cfg`, set `Mode`, `CleanupAnim`,
`LayoutExit`, `Registers`, `Fixed`, and keep the `INVARIANT` lines you want.

From the repository root, `node tests/models.mjs` checks the four models with the other models of
`tlasm.json`.

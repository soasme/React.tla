# @radix-ui/react-presence 1.1.17 under React.tla

Model and real-React repros for `<Presence>` of
[Radix Primitives](https://github.com/radix-ui/primitives) (package
`@radix-ui/react-presence` 1.1.17, release commit
`ae67d893d5baa65cd3fd155447dce618f0ab3802`). No code of the project is copied here.
The write-up is [docs/bugs-found/radix-presence.md](../../docs/bugs-found/radix-presence.md).

| file | what it is |
|---|---|
| `Presence.tla/.cfg` | `usePresence` and `useStateMachine` (`mounted`, `unmountSuspended`, `unmounted`), the ref callback that adds and removes the `animationstart`, `animationcancel` and `animationend` listeners, the `prevAnimationName` and `mountAnimationName` refs, and a Dialog-like page that toggles `present`, gives the content a new key and unmounts the Presence. A small browser: one CSS animation per `data-state`, events dispatched in order. Six invariants. As committed (`Prefix = TRUE`) `ExitNotCut` is violated. |
| `PresenceFixed.tla/.cfg` | the same with `Fixed = TRUE` (the change the write-up describes): the six invariants hold. |
| `run.sh` | Runs the invariants on 10 setups, on React 18 and 19, StrictMode on and off, as the library is and with the change: 40 runs, and checks every exit code. |
| `mutations.sh` | Breaks one line of the model for each invariant and checks that the invariant fails. |
| `repro.test.mjs` | The two bugs in real React with `@radix-ui/react-presence` 1.1.17 from npm, in jsdom, and 3 controls. The bug tests fail on purpose. `npm run test:patched` runs them on a copy with the change of the write-up: all pass. |
| `fuzz.mjs` | Random orders of toggles, new keys, browser events and animation ends against the real package; checks that content is shown exactly when `present` is true once everything has settled. |

## Run

Needs Node 20+, Java for Manyan, Manyan 0.38.x (`pip install manyan`), and network access.

```sh
cd examples/radix-presence
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
manyan -noGenerateSpecTE Presence.tla              # one counterexample, exit status 12
manyan -noGenerateSpecTE PresenceFixed.tla         # holds
./run.sh                                           # the 40 runs, about 15 minutes
./mutations.sh                                     # the invariants can fail
npm install
for v in 18 19; do npm run react:$v && npm test; node fuzz.mjs; done
```

`npm test` fails 4 of 14 tests on React 18.3.1 and on 19.3.1, with and without
StrictMode: bug 1 and bug 2 in each. The 10 other tests, the controls, pass.
`node fuzz.mjs [runs] [steps] [seed]` prints the number of runs that ended in the
wrong state: 0. `npm run test:patched` makes a copy of the installed package with one
line changed (the check of the current animation), next to it in `node_modules`, and
passes all 14 tests.

To run one invariant on one setup by hand, copy `Presence.cfg`, set `Prefix`,
`Rekey`, `CanUnmount`, `EnterAnim`, `ExitAnim`, `MaxEvents` and `Fixed`, and keep
the `INVARIANT` lines you want.

From the repository root, `node tests/models.mjs` checks `Presence.tla` and
`PresenceFixed.tla` with the other models of `tlasm.json`.

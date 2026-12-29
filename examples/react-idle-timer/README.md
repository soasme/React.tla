# react-idle-timer 5.7.3 under React.tla

Models `useIdleTimer` of [react-idle-timer](https://github.com/SupremeTechnopriest/react-idle-timer)
5.7.3 (`51bd8cbed842b151dfbbeb96af047ac5a6fc9b7b`, the npm `latest` and the code the repro tests
install). The write-up is in [docs/bugs-found/react-idle-timer.md](../../docs/bugs-found/react-idle-timer.md).

| file | what it is |
|---|---|
| `IdleLib.tla` | the hook's refs and its functions (`start`, `reset`, `activate`, `pause`, `resume`, `toggleIdleState`, `togglePrompted`, `toggleIdle`, `toggleActive`, `eventHandler`, the effects, the cleanup of the mount effect, the debounced `onAction`) as TLA+ operators, each pointing at the function of `useIdleTimer.tsx` it follows |
| `IdleTimer.tla`, `.cfg` | a component using the hook, with a parent that changes `timeout` and `debounce` and unmounts it; one button for each of `pause`, `resume`, `reset`, `activate`, and a user's activity on the document |
| `IdleTimerFixed.tla`, `IdleTimerFixedStop.tla`, `IdleTimerFixedUnmount.tla`, and their `.cfg` | the same with `Fixed = TRUE`: the fixes suggested in the write-up; the invariants hold |
| `CrossTab.tla`, `.cfg` | two tabs on one channel name (`crossTab: true`): the `TabManager` registry, the messages between tabs as FIFO queues that are delivered by tasks, the timers |
| `CrossTabFixed.tla`, `.cfg` | the same with `Fixed = TRUE` |
| `check.sh` | the models on React 18 and 19, StrictMode on and off, one invariant at a time, with and without the fixes |
| `repro/` | the counterexamples on the published package in real React 18.3.1 and 19.3.1 |

## Rerun the models

Needs [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 or later.

```sh
cd examples/react-idle-timer
./check.sh          # exit 12 is a violated invariant; takes about 5 minutes
manyan -DTLA-Library=../../modules -noGenerateSpecTE IdleTimer.tla   # prints a counterexample
manyan -DTLA-Library=../../modules -noGenerateSpecTE CrossTab.tla
manyan -DTLA-Library=../../modules -noGenerateSpecTE IdleTimerFixed.tla   # no error
```

`check.sh` writes nothing into the repository. The six specs are also listed in the repository's
`tlasm.json`, so `node tests/models.mjs` runs them (`IdleTimer` and `CrossTab` are expected to fail,
with a safety failure; the others to pass).

## Rerun the repro in real React

```sh
cd examples/react-idle-timer/repro
for v in 18 19; do npm ci --prefix react-$v; done
REACT=18 node --test --test-force-exit --test-reporter=spec react-idle-timer.test.mjs
REACT=19 node --test --test-force-exit --test-reporter=spec react-idle-timer.test.mjs
```

Each test asserts what must hold, so a failing test is a bug that reproduced. 22 tests fail (the
bugs, each with StrictMode on and off) and 8 pass (controls, and `syncTimers`). The tests use Node's
mock timers (`setTimeout` and `Date`), `jsdom` with React's `act`, and the package's own
`BroadcastChannel` polyfill for two "tabs" in one window.

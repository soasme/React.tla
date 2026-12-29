# use-debounce 10.1.3 under React.tla

Models `useDebouncedCallback` of [use-debounce](https://github.com/xnimorz/use-debounce)
10.1.3 (`030d7e1a3a3b24c830c6f0be77d48ff2f4a18183`, the `10.1.3` commit; the npm
`latest` and the code the repro tests install). The write-up is in
[docs/bugs-found/use-debounce.md](../../docs/bugs-found/use-debounce.md).

| file | what it is |
|---|---|
| `DebounceLib.tla` | the hook's refs and its functions (`debounced()`, `flush`, `cancel`, `timerExpired`, the mount effect) as TLA+ operators, each pointing at the part of `useDebouncedCallback.ts` it follows |
| `UseDebounce.tla`, `.cfg` | a component using the hook, mounted and unmounted by a parent; React.tla's StrictMode and React 18 or 19 |
| `UseDebounceActivity.tla`, `.cfg` | the same hook under React 19's `<Activity>`, written by hand since React.tla has no Activity (#32) |
| `check.sh` | the model on React 18 and 19, StrictMode on and off, several option sets |
| `repro/` | the counterexamples on the published package in real React 18.3.1 and 19.3.1 |

## Rerun the models

Needs [Manyan](https://github.com/soasme/manyan/releases) 0.38.0.

```sh
cd examples/use-debounce
./check.sh          # exit 12 is a violated invariant
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseDebounce.tla          # prints the counterexample
manyan -DTLA-Library=../../modules -noGenerateSpecTE UseDebounceActivity.tla
```

`check.sh` writes nothing into the repository. The two specs are also listed in
the repository's `tlasm.json`, so `node tests/models.mjs` runs them (both are
expected to fail, with a safety failure).

## Rerun the repro in real React

```sh
cd examples/use-debounce/repro
for v in 18 19; do npm ci --prefix react-$v; done
REACT=18 node --test --test-force-exit use-debounce.test.mjs
REACT=19 node --test --test-force-exit use-debounce.test.mjs
```

Each test asserts what must hold, so a failing test is a bug that reproduced.
The tests use Node's mock timers (`setTimeout` and `Date`) for the wait, and
`jsdom` with React's `act`. React 18 has no public `<Activity>`, so those two
tests are skipped on 18.

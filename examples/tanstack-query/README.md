# TanStack Query 5.109.0: fetch, cancel, retry and the observer of `useQuery`

A model of one `useQuery` (the `Query` fetch, cancel and retry state machine, the
`QueryObserver` that watches it, and the effect order of `useBaseQuery`), and tests
that replay its counterexamples on the published `@tanstack/react-query` package in
real React 18 and 19.

The write-up, with the bugs found, is
[`docs/bugs-found/tanstack-query.md`](../../docs/bugs-found/tanstack-query.md).

| file | what it is |
|---|---|
| `TanstackQuery.tla`, `TanstackQuery.cfg` | the model, and a check that finds the bugs |
| `TanstackQueryFixed.tla`, `TanstackQueryFixed.cfg` | the same model with the fixes switched on; the check passes |
| `run.sh` | runs one invariant at a time on React 18 and 19, StrictMode on and off |
| `repro/` | the tests on real React: `react-18/` and `react-19/` hold the lockfiles, `tanstack-query.repro.test.mjs` the tests |

## Run the model

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.x (`pip install manyan`) and Java.
From this directory in a clone of React.tla:

```sh
# Finds a counterexample: exit status 12, with the trace printed.
manyan -DTLA-Library=../../modules -noGenerateSpecTE TanstackQuery.tla

# With the fixes: exit status 0, 15,183 states.
manyan -DTLA-Library=../../modules -noGenerateSpecTE TanstackQueryFixed.tla

# Each invariant alone, on React 18 and 19, StrictMode off and on. Extra arguments set constants.
./run.sh
./run.sh StaleZero=TRUE
./run.sh UsesSignal=TRUE
```

The first run stops at the first violated invariant. To see each bug, keep one
`INVARIANT` line in `TanstackQuery.cfg` (`run.sh` does that): `InvalidationKept` is
bug 1, and with `FixInvalidate = 1` bug 2; `NoLostRetry` is bug 3.

Constants of `TanstackQuery.cfg`:

| constant | meaning |
|---|---|
| `StaleZero` | `staleTime`: `TRUE` is 0 (the default, data is always stale), `FALSE` is `Infinity` |
| `Retry` | the `retry` option, 0 or 1 |
| `UsesSignal` | the `queryFn` reads `context.signal` (an unmount then cancels the fetch and reverts it) |
| `MaxEvents` | toggles, mutations, focus events and refetches the checker may use (5) |
| `FixInvalidate` | 0 as written; 1 an observer gets a trailing fetch when it was invalidated during a fetch; 2 the query also stays invalidated when it has no observer |
| `FixRetry` | subscribing continues a retry that an unmount cancelled |

`CONSTRAINT Small == Bounded(3, 0)` allows 3 mounts of the root's children. StrictMode
and React 18 or 19 give the same states for this model, because the replay of effects
and the lifecycle are atomic steps here; the tests on real React cover both.

## Run the tests on real React

You need Node 22 or later.

```sh
cd examples/tanstack-query/repro
npm run install:all     # npm ci in react-18/ (React 18.3.1) and react-19/ (React 19.3.1)
npm test                # runs the tests on both
```

Or one version: `npm run test:18`, `npm run test:19`. Each test runs with and without
`<StrictMode>`, 16 per React version in all (8 bug tests, 8 controls).

A test **passes when the bug is reproduced**: it asserts the wrong behaviour and says so
in its message, so the suite is green while the bug exists and goes red when
`@tanstack/react-query` fixes it. The tests named `control:` run the same steps without
the cause and show the correct behaviour. They use `@tanstack/react-query@5.109.0` from
npm, controlled promises for the `queryFn`, jsdom, and `@testing-library/react`.

Expected output (React 19, shortened):

```
ok 1 - [React 19.3.1, @tanstack/react-query 5.109.0, StrictMode off] invalidateQueries during the first fetch is forgotten: the page keeps data from before it
ok 2 - [React 19.3.1, @tanstack/react-query 5.109.0, StrictMode off] control: invalidateQueries during a refetch restarts it and shows the server's data
ok 3 - ... invalidateQueries while the page is unmounted and a fetch runs is forgotten: a later mount shows old data
ok 4 - ... control: invalidateQueries while the page is unmounted after the fetch ended makes a later mount refetch
ok 5 - ... an unmount in the retry delay of a refetch cancels the retry for a page that mounts again
ok 6 - ... a refetch that fails after an unmount and a mount without fetch is not retried
ok 7 - ... control: the same failure without the unmount is retried
ok 8 - ... control: without the unmount the same retry runs and succeeds
...
# tests 16
# pass 16
# fail 0
```

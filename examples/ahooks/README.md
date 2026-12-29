# ahooks 3.11.0: `useRequest` and its plugins

A model of `useRequest` of [ahooks](https://github.com/alibaba/hooks) (the `Fetch`
class and the plugins loading delay, polling, retry, cache with `staleTime`, and
`ready`), with run, cancel, mutate, unmount, and requests that answer or fail in
any order. And tests that replay its counterexamples on the published `ahooks`
package in real React 18 and 19.

The write-up, with the bugs found, is
[`docs/bugs-found/ahooks.md`](../../docs/bugs-found/ahooks.md).

| file | what it is |
|---|---|
| `Ahooks.tla`, `Ahooks.cfg` | the model; the cfg turns every plugin off and every fix off |
| `check.sh` | runs the model with one invariant and the constants you give it |
| `run-all.sh` | runs every check of the write-up, on React 18 and 19, StrictMode on and off |
| `repro/` | the tests on real React: `react-18/` and `react-19/` hold the lockfiles, `ahooks.repro.test.mjs` the tests |

## Run the model

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.x (`pip install manyan` also works). From this directory in a clone of React.tla:

```sh
# bug 1: exit 12, with the trace printed
./check.sh NoStuckLoading ""

# bug 2: polling and a cache with staleTime
./check.sh PollingAlive "UsePolling=TRUE UseCache=TRUE"

# the same with the fix switched on: exit 0
./check.sh PollingAlive "UsePolling=TRUE UseCache=TRUE FixReturn=TRUE FixStop=TRUE"

# everything (about 25 minutes)
./run-all.sh
```

`check.sh INVARIANT "Name=Value ..."` copies the model, keeps one `INVARIANT`
line, sets the constants and runs Manyan. `MANYAN=/path/to/manyan` picks the
binary. Exit status 12 is a violated invariant, 0 holds.

Constants of `Ahooks.cfg` (`ReactMajor` and `StrictMode` too):

| constant | meaning |
|---|---|
| `UseLoadingDelay`, `UsePolling`, `UseRetry`, `UseCache` | the plugin is on (`loadingDelay`, `pollingInterval`, `retryCount`, `cacheKey` with `staleTime`) |
| `HasPeer` | a second hook `B` on the same `cacheKey`; `A` can be unmounted, `B` stays |
| `RetryCount` | `retryCount` (1) |
| `MaxEvents` | clicks, `ready` changes, server updates, cache ageing and mutates in all (3) |
| `FixStop` | a run that stops because `ready` is false does not supersede the request in flight (bug 1) |
| `FixReturn` | a run answered from a fresh cache also runs the plugins' `onFinally` (bugs 2 and 3) |
| `FixUnsub` | the cache plugin's unsubscribe does nothing when the hook is not subscribed (bug 4) |
| `FixResub` | the cache plugin subscribes again when the effects of the hook run again (bug 5) |

Invariants: `NoStuckLoading`, `PollingAlive`, `NoTimerAfterUnmount`, `Subscribed`
(see the write-up). `CONSTRAINT Small == Bounded(4, 8) /\ world.tid <= 10`
allows 4 mounts of each component, 8 tasks in flight, and 10 timers started in
all; it cuts runs that poll a long time.

## Run the tests on real React

You need Node 22 or later.

```sh
cd examples/ahooks/repro
npm run install:all     # npm ci in react-18/ (React 18.3.1) and react-19/ (React 19.3.1)
npm test                # runs the tests on both
```

Or one version: `npm run test:18`, `npm run test:19`. The tests use real timers
(a few hundred milliseconds each), jsdom and `@testing-library/react`. A test
**passes when the bug is reproduced**: it asserts the wrong behaviour and says so
in its message, so the suite is green while the bug exists and goes red when
`ahooks` fixes it. The tests named `control:` run the same steps without the
cause and show the correct behaviour. They use `ahooks@3.11.0` from npm.

To run the same tests on another build of ahooks, build it to one CommonJS file
that keeps `react` external, put the file inside `react-19/node_modules/` (so
that `react` resolves), and set `AHOOKS_BUNDLE`:

```sh
git clone https://github.com/alibaba/hooks && cd hooks   # read only
npx esbuild packages/hooks/src/index.ts --bundle --platform=node --format=cjs \
  --external:react --external:react-dom --outfile=/path/to/react-19/node_modules/ahooks-other.cjs
cd /path/to/examples/ahooks/repro/react-19
AHOOKS_BUNDLE=$PWD/node_modules/ahooks-other.cjs node --test --test-force-exit ../ahooks.repro.test.mjs
```

(`esbuild` needs `lodash` to resolve from the clone: link `react-19/node_modules` as `hooks/node_modules`.)
This is how the write-up checks the tests against `master`.

Expected output on `ahooks@3.11.0` (React 19, shortened):

```
ok 1 - [React 19.3.1, ahooks 3.11.0, StrictMode off] a run() while ready is false discards the request in flight and leaves loading true
ok 2 - [React 19.3.1, ahooks 3.11.0, StrictMode off] control: without the run() the answer is shown and loading is false
...
# tests 16
# pass 16
# fail 0
```

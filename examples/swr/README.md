# SWR 2.5.1: request bookkeeping of `useSWR`

A model of how `useSWR` keeps track of requests (deduplication, revalidation
on mount and on focus, `mutate` with and without data, optimistic updates,
responses that arrive in any order), and tests that replay its counterexamples
on the published `swr` package in real React 18 and 19.

The write-up, with the bugs found, is
[`docs/bugs-found/swr.md`](../../docs/bugs-found/swr.md).

| file | what it is |
|---|---|
| `Swr.tla`, `Swr.cfg` | the model, and a check that finds the bugs |
| `SwrFixed.cfg` | the same model with the three fixes switched on; the check passes |
| `repro/` | the tests on real React: `react-18/` and `react-19/` hold the lockfiles, `swr.repro.test.mjs` the tests |

## Run the model

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install manyan==0.38.0` also works) and Java.
From this directory in a clone of React.tla:

```sh
# Finds a counterexample: exit status 12, with the trace printed.
manyan -DTLA-Library=../../modules -noGenerateSpecTE Swr.tla

# One invariant at a time (edit the INVARIANT lines of Swr.cfg), or all four with the fixes: exit status 0.
manyan -DTLA-Library=../../modules -noGenerateSpecTE -config SwrFixed.cfg Swr.tla
```

The first run stops at the first violated invariant. To see each bug, keep one
`INVARIANT` line in `Swr.cfg`: `ErrorIsCurrent`, `NoStuckSpinner`,
`ShowsServerData` or `NotEmpty`. To change the React version or StrictMode, set
`ReactMajor` (`18` or `19`) and `StrictMode` in the cfg. `HasReader = FALSE`
removes the second hook; `NoStuckSpinner` and `ShowsServerData` then hold.
The fixed run takes about 30 seconds and visits 147,312 states.

Constants of `Swr.cfg`:

| constant | meaning |
|---|---|
| `HasReader` | the page also has a hook `useSWR(key)` without a fetcher, mounted before the one with a fetcher |
| `MaxEvents` | how many clicks, focus events, `mutate` calls and cache clears the checker may use (3) |
| `FixStaleError`, `FixOrphan`, `FixClear` | switch the fix for bug 1, 2 and 3 on in the model |

`CONSTRAINT Small == Bounded(3, 6)` allows 3 mounts of each component and 6
tasks in flight. It cuts runs that remount a component three times.

## Run the tests on real React

You need Node 22 or later.

```sh
cd examples/swr/repro
npm run install:all     # npm ci in react-18/ (React 18.3.1) and react-19/ (React 19.3.1)
npm test                # runs the tests on both
```

Or one version: `npm run test:18`, `npm run test:19`. Each test runs with and
without `<StrictMode>`, 14 per React version in all.

A test **passes when the bug is reproduced**: it asserts the wrong behaviour and
says so in its message, so the suite is green while the bug exists and goes red
when `swr` fixes it. The tests named `control:` run the same steps without the
cause and show the correct behaviour. They use `swr@2.5.1` from npm, controlled
promises for the fetcher, jsdom, and `@testing-library/react`.

Expected output (React 19, shortened):

```
ok 1 - [React 19.3.1, swr 2.5.1, StrictMode off] a failure of a replaced request shows as the error of newer data
ok 2 - [React 19.3.1, swr 2.5.1, StrictMode off] mutate() with a fetcherless hook mounted first drops the request in flight
ok 3 - [React 19.3.1, swr 2.5.1, StrictMode off] a rolled back optimistic update leaves the cache empty when a fetcherless hook is first
ok 4 - [React 19.3.1, swr 2.5.1, StrictMode off] after a failed second optimistic update the hook keeps a value the server never had
ok 5 - [React 19.3.1, swr 2.5.1, StrictMode off] a hook mounted within dedupingInterval of a cache clear never fetches
ok 6 - [React 19.3.1, swr 2.5.1, StrictMode off] control: without the fetcherless hook mutate() starts a request
ok 7 - [React 19.3.1, swr 2.5.1, StrictMode off] control: a hook mounted after dedupingInterval fetches again
...
# tests 14
# pass 14
# fail 0
```

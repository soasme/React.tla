# @tanstack/react-virtual 3.15.5 under React.tla

Model and real-React repro of the follow-on-append decision of `useVirtualizer` in
[TanStack Virtual](https://github.com/TanStack/virtual): `@tanstack/react-virtual` 3.15.5 over
`@tanstack/virtual-core` 3.22.3 (tag `@tanstack/react-virtual@3.15.5`, commit
`8235608ec222a82bb2a990f6c56f0e7ffcc15a2d`). No code of the project is copied here. The write-up is
[docs/bugs-found/tanstack-virtual.md](../../docs/bugs-found/tanstack-virtual.md).

| file | what it is |
|---|---|
| `FollowOnAppend.tla`, `FollowOnAppend.cfg` | the model; the `.cfg` as committed finds a violation in under a second |
| `FollowOnAppendFixed.tla`, `FollowOnAppendFixed.cfg` | the same model with the repair (`Fixed = TRUE`); both invariants hold |
| `run.sh` | each invariant, with and without the repair, React 18 and 19, StrictMode on and off |
| `repro/` | the repro tests, on the published `@tanstack/react-virtual@3.15.5` and real React 18.3.1 and 19.3.1 |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install manyan` also works).
From the repository root, this checks every model of `tlasm.json`, these two included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see the counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE FollowOnAppend.tla
./run.sh        # 16 runs, about a second
```

The constants of the `.cfg` that change what is checked:

| constant | meaning |
|---|---|
| `ReactMajor`, `StrictMode` | `18` or `19`; `TRUE` for `<StrictMode>` |
| `Fixed` | `TRUE`: a render that decides no follow clears a pending one (the repair the model checks, not the project's code) |
| `INVARIANT` | `NoYankWithoutAppend` (the list scrolled to the end at a commit that showed no new row) or `FollowOnlyAtEnd` (it did so while the user was not at the end) |

The bound is `Small`: 2 mounts, no tasks, at most 2 scroll events. The model has one list, one
append (inside a transition whose sibling suspends), and the user scrolling to and from the end.

## Run the repros

The tests import the published `@tanstack/react-virtual@3.15.5` from npm, with jsdom, on React 18.3.1
and 19.3.1. jsdom has no layout, so `harness.mjs` gives the scroll element a height, a `scrollTop`
that clamps to the content and a `scrollTo` that reports the scroll in a later task, as a browser
does; the rows are 20px high. A test passes when the bug reproduces (it asserts the wrong behaviour
and says so), so the suite is green while the bug exists. The tests named `control:` show the correct
behaviour.

```sh
cd repro
npm run install:all       # or npm ci in react-18 and react-19
npm test                  # React 18.3.1, then 19.3.1
npm run test:19           # one of them
```

Expected on each React version: 10 tests `ok`.

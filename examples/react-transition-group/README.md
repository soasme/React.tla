# react-transition-group 4.4.5 under React.tla

Models and real-React repros for `<Transition>`, `<CSSTransition>` and
`<TransitionGroup>` of
[react-transition-group](https://github.com/reactjs/react-transition-group) 4.4.5
(tag `v4.4.5`, commit `4cb51a9be0ebf508cb8f6506452097f7ebb874fe`). No code of the
project is copied here. The write-up is
[docs/bugs-found/react-transition-group.md](../../docs/bugs-found/react-transition-group.md).

| model | what it holds | `.cfg` as committed |
|---|---|---|
| `CSSTransition.tla` | `<CSSTransition>` over `<Transition>` under a parent that toggles `in`, re-renders and unmounts it; the class names on the node | `enter={false}`: violated (1 of 4 invariants) |
| `CSSTransitionNoExit.tla` | the same with `exit={false}` | violated (1 of 4) |
| `CSSTransitionFixed.tla` | `enter={false}` and `exit={false}` with the fix | holds |
| `CSSTransitionClean.tla` | `enter`, `exit`, `appear` and `unmountOnExit` on | holds (4 invariants) |
| `TransitionGroup.tla` | `<TransitionGroup>` with two keyed children that a parent adds and removes | holds (4 invariants) |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install
manyan` also works). From the repository root, this checks every model of
`tlasm.json`, these included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see one counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE CSSTransition.tla
```

`run.sh` checks each invariant on its own under React 18 and 19, with StrictMode
on and off, and prints one line for each:

```sh
./run.sh CSSTransition                        # enter={false}
./run.sh CSSTransition Enter=TRUE Exit=FALSE StartIn=TRUE
./run.sh CSSTransition Fixed=TRUE Enter=FALSE
./run.sh CSSTransitionClean
./run.sh TransitionGroup Enter=FALSE Appear=TRUE StartB=TRUE
```

A constant of the `.cfg` can be given as `Name=Value`. Exit status 12 of Manyan is a
violated invariant, 0 is a pass.

## Run the repros

The tests import the published `react-transition-group@4.4.5` from npm, with
jsdom, on React 18.3.1 and 19.3.1. A test fails when the library breaks its
invariant, so the five that reproduce a bug are expected to fail, and the four
controls to pass.

```sh
cd repro
npm run install:all      # or npm ci in react-18.3.1 and react-19.3.1
npm test                 # React 18.3.1, then 19.3.1
npm run test:19          # one of them
STRICT=1 npm run test:19 # inside <StrictMode>
```

Expected: tests 1, 1b, 2 and 3 `not ok` on both versions, with and without
`STRICT=1`; test 4 `not ok` on 19.3.1 only; the four controls `ok`.

`repro/fuzz.mjs` is a random run beyond the models: 300 sequences of adding and
removing two keyed children of a `<TransitionGroup>` with random `enter`, `exit`,
`appear` and StrictMode, checking the keys and the classes at rest:

```sh
cd repro && REPRO_DIR=react-19.3.1 N=300 node fuzz.mjs   # badKeys 0, badClass 10
```

# cmdk 1.1.1 under React.tla

Models and real-React repros for the selection, search and store of `<Command>` in
[cmdk](https://github.com/pacocoursey/cmdk) 1.1.1 (tag `v1.1.1`, commit
`fb4ea04e9ec211777fbb39c6104e3c5f2ee107d2`, the npm `latest`; `cmdk/src/index.tsx` is unchanged on `main` since).
No code of the project is copied here, only short quotes in the comments. The write-up is
[docs/bugs-found/cmdk.md](../../docs/bugs-found/cmdk.md).

| model | what it holds | `.cfg` as committed |
|---|---|---|
| `Cmdk.tla` | uncontrolled `<Command>`: the store in `world`, `useCmdk` over `useSyncExternalStore`, `useScheduleLayoutEffect`, items that mount, unmount, are replaced and renamed, search, pointer and arrow keys | violated (first of 6 invariants: `ActiveDescendant`) |
| `CmdkControlled.tla` | the same with `<Command value onValueChange>` and a parent that never accepts the value | violated |
| `CmdkFixed.tla` | the same with the six changes of the write-up, `loop` on | holds (6 of 6) |
| `CmdkControlledFixed.tla` | controlled, the parent accepts the value, the same changes | holds (6 of 6) |
| `CmdkSort.tla` | `sort()` of the groups after a search, which finds each group's element in the DOM by `data-value` | violated (`BestFirst`) |
| `CmdkSortFixed.tla` | the same, looking for the group's value | holds |

The `*Fixed` and `*Controlled*` files only extend `Cmdk.tla` and set constants in their `.cfg`.
`Events` in the `.cfg` is the set of changes the parent may make to the item list (`add`, `addInfer`,
`removeFirst`, `swap`, `rename`); with `{"swap"}` or `{"rename"}` alone, `SomethingSelected` shows each of
its two counterexamples.

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 or later (`pip install manyan`
works). From the repository root this checks every model of `tlasm.json`, these included, as CI does:

```sh
node tests/models.mjs                      # with manyan on PATH
node tests/models.mjs --tlc tla2tools.jar  # the same under TLC 1.8.0
```

To see one counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE Cmdk.tla
```

`run.sh` checks each invariant of a model on its own under React 18 and 19, with StrictMode on and
off, and prints one line for each. A constant of the `.cfg` can be given as `Name=Value`:

```sh
./run.sh Cmdk                               # 24 lines; ControlledShown holds (uncontrolled)
./run.sh Cmdk 'Events={"swap"}'             # SomethingSelected: the swap counterexample
./run.sh CmdkControlled                     # ControlledShown is violated
./run.sh CmdkFixed                          # all holds
```

Exit status 12 of Manyan is a violated invariant, 0 is a pass.

## Run the repros

The tests import the published `cmdk@1.1.1` from npm, with jsdom, on React 18.3.1 and 19.3.1. A test
fails when the library breaks its invariant, so the nine that reproduce a bug are expected to fail, and
the eight controls and the `Command.Dialog` test to pass.

```sh
cd repro
npm run install:all      # npm ci in react-18.3.1 and react-19.3.1
npm test                 # React 18.3.1, then 19.3.1
npm run test:19          # one of them
STRICT=1 npm run test:19 # inside <StrictMode>
```

Expected, on both versions with and without `STRICT=1`: tests 1, 3, 5, 7, 9, 10, 12, 14 and 16 `not ok`
(bugs 1 to 8; bug 5 has two tests; bug 8 is not in the model), every `control` `ok`, and test 18 (`Command.Dialog`) `ok`. The run takes about 2 seconds for each
React version.

# react-hook-form 7.94.0 under React.tla

Model and real-React repros for the `isSubmitting` and `isValidating` flags of
`useForm` in [react-hook-form](https://github.com/react-hook-form/react-hook-form)
7.94.0 (tag `v7.94.0`, commit `236477d0660dc03c99f8f194a0c3399dce7fe229`). No code
of the project is copied here. The write-up is
[docs/bugs-found/react-hook-form.md](../../docs/bugs-found/react-hook-form.md).

| file | what it is |
|---|---|
| `FormState.tla`, `FormState.cfg` | the form control outside React, `useForm`'s copy of its state, overlapping submits and async validations; violated (2 invariants) |
| `FormStateFixed.tla`, `FormStateFixed.cfg` | the same with `Fixed = TRUE` (a flag clears when the last run ends); holds |
| `run-models.sh` | each invariant alone, React 18 and 19, StrictMode on and off, `Fixed` off and on |
| `repro.test.mjs`, `react-18/`, `react-19/` | the same orders on the published `react-hook-form@7.94.0` in real React |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.0 (`pip install manyan`
works). From the repository root, `node tests/models.mjs` checks them as CI does. To see
a counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE FormState.tla        # exit 12
manyan -DTLA-Library=../../modules -noGenerateSpecTE FormStateFixed.tla   # exit 0
./run-models.sh                                                            # 16 lines
```

## Run the repros

Needs Node 20 or later.

```sh
(cd react-18 && npm install && npm test)   # React 18.3.1
(cd react-19 && npm install && npm test)   # React 19.3.1
```

Each directory installs `react-hook-form@7.94.0` from npm. Each test fails on its last
assertion, which is the bug: 4 of 4 fail under each React (2 bugs, StrictMode off and on).

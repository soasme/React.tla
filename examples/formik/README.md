# formik 2.4.9 under React.tla

Model and real-React repros for the state and async work of `useFormik` in
[formik](https://github.com/jaredpalmer/formik) 2.4.9 (tag `formik@2.4.9`, commit
`91475adbf33579561e580eceea0c031f4ec2e992`): validation on change and blur, submit,
`setFieldValue` and `setValues`, `enableReinitialize`, unmount. No code of the project is
copied here. The write-up is [docs/bugs-found/formik.md](../../docs/bugs-found/formik.md).

| file | what it is |
|---|---|
| `Formik.tla`, `Formik.cfg` | `useFormik` as written (`Fixes = {}`): a ref that holds the state, handlers that see the last commit, async validation and submit; violated (6 invariants) |
| `FormikFixed.tla`, `FormikFixed.cfg` | the same with every fix in `Fixes`; holds |
| `run-models.sh` | one scenario per bug and an unmount scenario, React 18 and 19, StrictMode off and on, `Fixes` off and on |
| `repro.test.mjs`, `react-18/`, `react-19/` | the same orders on the published `formik@2.4.9` in real React |

## Run the models

You need [Manyan](https://github.com/soasme/manyan/releases) 0.38.x (`pip install manyan`
works). From the repository root, `node tests/models.mjs` checks them as CI does. To see a
counterexample, from this directory:

```sh
manyan -DTLA-Library=../../modules -noGenerateSpecTE Formik.tla        # exit 12
manyan -DTLA-Library=../../modules -noGenerateSpecTE FormikFixed.tla   # exit 0
./run-models.sh                                                         # 72 lines, about 15 s
```

`run-models.sh` expects exit 12 for `bug1` to `bug8` with fixes off and exit 0 for every
line with fixes on and for `unmount`.

## Run the repros

Needs Node 20 or later.

```sh
(cd react-18 && npm install && npm test)   # React 18.3.1
(cd react-19 && npm install && npm test)   # React 19.3.1
```

Each directory installs `formik@2.4.9` from npm. 18 tests fail under each React, which is
the bug in each (9 tests, StrictMode off and on); the 2 control tests pass.

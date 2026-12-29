# react-hook-form 7.94.0

**Project:** [react-hook-form/react-hook-form](https://github.com/react-hook-form/react-hook-form),
package `react-hook-form` 7.94.0 (latest release), tag `v7.94.0`, commit
`236477d0660dc03c99f8f194a0c3399dce7fe229`. Read-only clone; the model quotes no project
code beyond one-line comments with the source line. Nothing was posted upstream.
**Checked with:** Manyan 0.38.0 and TLC 1.8.0 (CI runs both), React.tla 0.2.0, real
React 18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 2 bugs, both reproduced in real React 18 and 19, StrictMode on and off.

Everything is in [`examples/react-hook-form/`](../../examples/react-hook-form).

## What was modelled

`src/logic/createFormControl.ts` (2822 lines) and `src/useForm.ts` (276), narrowed to
the flags a component reads from `formState` while work is in flight:

| model | what it holds |
|---|---|
| `FormState.tla` | a component that calls `useForm`, with a submit button that is not disabled and an input with an async `validate`. The form control is outside React (`World`): `isSubmitting` is set at the start of `handleSubmit` and cleared at its end (`createFormControl.ts` 2276, 2360); `isValidating` is set by `onChange` before the validator runs and cleared after it (1612, 1627). `useForm` copies the control's state into `useState` on each notification (`useForm.ts`, layout effect). Each run is a task; tasks finish in any order. |

Bounds: up to 2 submits and 2 changes, at most 3 tasks in flight, 2 mounts.

## Invariants

| invariant | in React terms |
|---|---|
| `SubmittingMatchesRuns` | when React is at rest, `isSubmitting` is true exactly while some `handleSubmit` call has not finished |
| `ValidatingMatchesRuns` | when React is at rest, `isValidating` is true exactly while some field validation has not finished |

Each fails on the code as written (exit 12) and holds with the fix (exit 0), under
React 18 and 19, StrictMode on and off (`run-models.sh`, 16 runs).

## Bugs

### 1. `isSubmitting` goes false while a second submit is still running

*Severity: medium (a lost update of UI state; a form that gates on `isSubmitting`
stops protecting the request that is still in flight).*

Counterexample (`FormState.tla`, 8 states): the user triggers `handleSubmit` and, before
`onValid` of the first returns, triggers it again (the button is not disabled, or the
form autosaves on change). Screen: `isSubmitting` true. The first `onValid` settles; the
control sends `isSubmitting: false` unconditionally (`createFormControl.ts:2360`). The
screen shows `isSubmitting` false while the second request is in flight.

Repro, `examples/react-hook-form/repro.test.mjs`, test "isSubmitting stays true while a
second submit is running":

```
$ (cd react-19 && npm test)
# react 19.3.1, react-hook-form 7.94.0
not ok 1 - isSubmitting stays true while a second submit is running
  expected: 'submitting'
  actual: 'idle'
```

React 18.3.1 gives the same, with and without StrictMode (4 tests per React fail).
A button that is `disabled={isSubmitting}` hides this for clicks; it still shows for
`handleSubmit` calls from code (autosave, Enter in a form without a disabled default
button, two forms sharing one `useForm`).

Upstream: fixed on `master` by PR
[#14283](https://github.com/react-hook-form/react-hook-form/pull/14283) "keep isSubmitting
true until all concurrent submits settle" (merged; no release tag contains it yet, so
7.94.0 still has the bug). Not re-run against `master`.

### 2. `isValidating` goes false while a second field validation is still running

*Severity: low (the indicator is wrong for the length of the slower
validation; code that waits on `isValidating`, such as a "Save" gate, proceeds early).*

Counterexample: the user types twice; each change starts the field's async validator
(`createFormControl.ts:1612` sets the flag). The validator of the first value settles and
`_updateIsValidating` unsets the field from `validatingFields` (`:1627`); a field has one
entry, not one per run. The screen shows `isValidating` false while the second
validator runs. The stale-result guard (`_isStale`) does not apply: it only follows
`resetField`/`reset`, not later typing.

Repro, test "isValidating stays true while a second validation is running":

```
$ (cd react-19 && npm test)
not ok 2 - isValidating stays true while a second validation is running
  expected: 'validating'
  actual: 'idle'
```

Same on React 18.3.1, StrictMode on and off.

Upstream: no issue found. Two PRs proposed the fix and were closed without merging:
[#14079](https://github.com/react-hook-form/react-hook-form/pull/14079) "keep
isValidating until the latest field validation settles" and
[#14282](https://github.com/react-hook-form/react-hook-form/pull/14282) "keep
validatingFields set until overlapping async validations settle". Status for 7.94.0:
open (not fixed). Not re-run against `master`.

## Not modelled

`useFieldArray` (`append`, `remove`); `useWatch` and `watch`; `setValue`; `Controller`;
`reset`, `resetField` and the stale-id logic they keep; resolvers and `trigger`;
`delayError`; `shouldUnregister`; the `values` prop and `useResyncOnReconnect`;
the `isValid` call ids; errors thrown by `onValid`; focus and DOM behaviour; the
`validate` of `useForm` props. The model has one field and one flag per run kind.
React.tla gaps: none hit, so no issues were filed.

## Rerun

```sh
node tests/models.mjs                      # CI's check, includes FormState and FormStateFixed
cd examples/react-hook-form && ./run-models.sh
(cd react-18 && npm install && npm test)
(cd react-19 && npm install && npm test)
```

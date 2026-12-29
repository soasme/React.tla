# formik 2.4.9

**Project:** [jaredpalmer/formik](https://github.com/jaredpalmer/formik), package `formik`
2.4.9 (latest release), tag `formik@2.4.9`, commit
`91475adbf33579561e580eceea0c031f4ec2e992`. Read-only clone; the model quotes no project
code beyond one-line comments with the source line. Nothing was posted upstream.
**Checked with:** Manyan 0.38.1 and TLC 1.8.0 (CI runs both), React.tla 0.2.0, real React
18.3.1 and 19.3.1 on jsdom 26.1.0.
**Result:** 8 bugs, all reproduced in real React 18 and 19, StrictMode on and off.

Everything is in [`examples/formik/`](../../examples/formik).

## What was modelled

`packages/formik/src/Formik.tsx` (1219 lines), the part that `useFormik` runs:

| model | what it holds |
|---|---|
| `Formik.tla` | a component that calls `useFormik({ enableReinitialize: true, validate: async, onSubmit: async })` with two inputs (`handleChange`, `handleBlur`), a submit button that is not disabled, and a parent that can change `initialValues` or remove the form. The state is not React state: it is `stateRef.current`, changed by `dispatch` (`:188`) through the reducer (`:57`), and `setIteration(x => x + 1)` only asks for a render. Every handler is a `useEventCallback` (`:1207`): the function goes into a ref in a layout effect, so it sees `state` as of the last commit. Validation (`:334`) sets `isValidating`, waits, then sets `isValidating` false and the errors, if still mounted. `submitForm` (`:742`): `SUBMIT_ATTEMPT`, validate, `onSubmit(state.values)`, `SUBMIT_SUCCESS` or `SUBMIT_FAILURE`. `enableReinitialize` (`:424`) calls `resetForm`. The parent's change of `initialValues` is the event `reload`; `close` unmounts. |

Values are 0 or 1 and 0 is invalid. Each validation and each `onSubmit` is a task; tasks
finish in any order. Bounds per scenario (`run-models.sh`): up to 3 changes, 1 blur, 2
submits, 1 reload, 1 close; at most 5 tasks in flight, 2 mounts.

## Invariants

| invariant | in React terms |
|---|---|
| `ErrorsMatchValues` | once a validation has run since the last reset and every validation has answered, the errors on screen are those of the values on screen |
| `ValuesKeepWrites` | the values on screen are the user's writes, each applied to the one before |
| `ValidatingMatchesRuns` | when React is at rest, `isValidating` is true exactly while some validation is in flight |
| `SubmittingMatchesRuns` | when React is at rest, `isSubmitting` is true exactly while some submit (validation or `onSubmit`) is in flight |
| `SubmitsValidValues` | `onSubmit` never gets values that fail the validation |
| `ResetIsClean` | a form that was reset and not validated since shows no errors |
| `NoLateDispatch` | nothing is dispatched after the form unmounted (the `isMounted` guards) |

Each of the first six fails on the code as written (exit 12) and holds with the fixes
(exit 0), under React 18 and 19, StrictMode off and on (`run-models.sh`, 72 runs).
`NoLateDispatch` holds with and without the fixes. It can fail: without the `isMounted`
test in the model it does. `FormikFixed.tla` (all fixes; 2 changes of any kind, 1 submit, 1 reload) holds over
20,190 distinct states. The same model with 1 blur holds over 262,365, and with 1 blur and
1 close over 793,352 (`MaxBlurs` and `MaxCloses` are 0 in `FormikFixed.cfg`).

## Bugs

### 1. An older validation answer replaces a newer one

*Severity: medium (errors that do not match the values, until the next change or submit;
a field the user filled in can show "required").*

Counterexample (`bug1`, 10 states): the user types in `a` twice. Each change starts a
validation of the values at that time (`validateFormWithHighPriority`, `:334`). The answer
of the second arrives first and the answer of the first arrives last. Each answer
dispatches `SET_ERRORS` unconditionally (`:340`), so the first one wins. The screen shows
the errors of the old value.

Repro, `repro.test.mjs`, test "an old validation answer replaces a newer one":

```
$ (cd react-19 && npm test)
# react 19.3.1, formik 2.4.9
not ok 1 - bug 1: an old validation answer replaces a newer one
  error: a is filled, yet it shows {"a":"required"}
```

Same on React 18.3.1, StrictMode on and off. The control test, with the answers in the
order they started, passes. The window is as long as the validators take to answer, and an
async validator (a server check for a username) answers in any order.

Upstream: not reported in this form. Related, open: formik#2669 "Stale validation" (a
field that was not changed shows an old error).

### 2. `isValidating` goes false while a validation is still in flight

*Severity: low (the indicator is wrong for the length of the slower validation).*

Counterexample (`bug2`, 9 states): the user types twice and two validations run. Each one
ends with `SET_ISVALIDATING false` (`:339`); the flag is a boolean, not a count. The first
answer clears it while the second is pending. A spinner or a "Save" gate on `isValidating`
proceeds early.

Repro, test "isValidating is false while a validation is in flight": fails with
`a validation is still in flight, but isValidating is false` on React 18.3.1 and 19.3.1,
StrictMode on and off.

Upstream: not reported in this form. Related, open: formik#2597 "useFormik validation
doesn't change isValidating" and #1624 (the flag is not set on change and blur), and the
docs PR #4093 "Clarify when Formik sets isValidating".

### 3. Two `setFieldValue` calls in one handler validate stale values

*Severity: medium (wrong errors; with `disabled={!isValid}` the form is stuck until the
next change).*

Counterexample (`bug3`, 8 states): a handler (or two effects of one commit, or two lines
after one `await`) calls `setFieldValue("a", ..)` and then `setFieldValue("b", ..)`. Both
write `stateRef`, so the values are right. Each then validates
`setIn(state.values, field, value)` (`:598`) where `state` is the last committed render
(`:186`, `useEventCallback`), so the second validation has the new `b` and the old `a`.
The validations answer: the form shows the errors of values that never existed together,
with `a` required although `a` is filled.

Repro, test "setFieldValue twice in one handler validates stale values":

```
not ok 4 - bug 3: setFieldValue twice in one handler validates stale values
  error: both fields are filled, yet it shows {"a":"required"}
```

Same on both Reacts, StrictMode on and off. It also happens when the validators resolve in
order.

Upstream: reported, open: formik#3754 "Multiple calls to setFieldValue inside async action
result in form errors". A fix PR is open: formik#4084 "fix: validate consecutive
setFieldValue calls correctly" (builds the values from `stateRef.current`). Not fixed in
2.4.9. Related, open: #2457 and #2083 (validation runs on old values after
`setFieldTouched`, the same stale `state.values`).

### 4. Two `setValues(fn)` calls in one handler lose the first update

*Severity: high (data loss: a write the user's code made is dropped without error).*

Counterexample (`bug4`, 8 states): `setValues(v => ({...v, a: 1}))` then
`setValues(v => ({...v, b: 1}))`. Each computes `values(state.values)` (`:563`) from the
last committed render, not from `stateRef`, and dispatches `SET_VALUES`, which replaces
the values. The second call overwrites the first: `a` goes back. React's `setState(fn)`
queues the functions one after the other; this does not. `setFieldValue(field, fn)` (`:584`)
reads `getIn(state.values, field)` the same way.

Repro, test "setValues(fn) twice in one handler loses the first update":

```
not ok 5 - bug 4: setValues(fn) twice in one handler loses the first update
  error: Expected values to be strictly deep-equal:  { a: '' (expected 'x'), b: 'y' }
```

Same on both Reacts, StrictMode on and off.

Upstream: not reported in this form. Related: the PR for bug 3 (#4084) changes
`setFieldValue` only, not `setValues`.

### 5. `isSubmitting` goes false while another submit is still running

*Severity: medium (a lost update of UI state: a button or overlay gated on `isSubmitting`
stops protecting the request that is still in flight).*

Counterexample (`bug5`, 9 states): `submitForm` runs twice before the first finishes
(autosave, a keyboard shortcut, a second trigger; a button with `disabled={isSubmitting}`
stops clicks but not calls from code). The first one to end dispatches `SUBMIT_FAILURE`
(`:788`, `:796`) or `SUBMIT_SUCCESS` (`:782`), and both set `isSubmitting` false. The
reducer holds a boolean, not a count.

Repro, two tests: "isSubmitting is false while a submit is in flight" (the first
`onSubmit` ends while the second is in flight) and "a failed submit clears isSubmitting of
one still validating" (the model's order):

```
not ok 6 - bug 5: isSubmitting is false while a submit is in flight
  error: the second onSubmit is in flight, but isSubmitting is false
not ok 7 - bug 5 (second order): a failed submit clears isSubmitting of one still validating
  error: the second submit is still validating, but isSubmitting is false
```

Same on both Reacts, StrictMode on and off.

Upstream: not reported in this form. Related, open: formik#1730 "isSubmitting resets to
false too early" (a synchronous `onSubmit`, v2.0.1-rc12).

### 6. `onSubmit` gets values that were not validated

*Severity: high (values that fail the validation reach `onSubmit`).*

Counterexample (`bug6`, 12 states): the user fills the form and submits. The validation of
those values is in flight. The user clears `a`; that starts another validation. The
submit's validation answers "valid" and `submitForm` calls `executeSubmit` (`:861`), which
passes `state.values` (the last commit), not the values that were validated. `onSubmit`
gets `a = ""`.

Repro, test "onSubmit gets values that were not validated":

```
not ok 8 - bug 6: onSubmit gets values that were not validated
  error: onSubmit got {"a":"","b":"y"}, which fails validation
```

Same on both Reacts, StrictMode on and off. The window is the time the validator takes.

Upstream: not reported in this form.

### 7. An old validation answer lands on a form that was just reinitialized

*Severity: low (a pristine form has errors from values it no longer holds; they stay until
the next validation, `isValid` is false in between).*

Counterexample (`bug7`, 10 states): the user types and a validation starts. The server data
arrives, `initialValues` changes, and the effect at `:424` calls `resetForm`, which sets
`errors` to `initialErrors` and clears `isValidating` (`:93`). The answer of the earlier
validation then arrives and dispatches `SET_ERRORS` (`:340`) for values that are gone.

Repro, test "an old validation answer lands on a reinitialized form":

```
not ok 9 - bug 7: an old validation answer lands on a reinitialized form
  error: a pristine form shows {"b":"required"}
```

Same on both Reacts, StrictMode on and off.

Upstream: not reported in this form. Related, open: formik#3640 "resetForm() displays
validation errors" (React Native) and #3051 (`validateOnMount` with `enableReinitialize`).

### 8. A reinitialize clears `isSubmitting` and `submitCount` while `onSubmit` is running

*Severity: low (narrow window; `resetForm` is documented to reset the state, but here the
caller is the `initialValues` prop, not code that asked for a reset).*

Counterexample (`bug8`, 9 states): the user submits and `onSubmit` is in flight. `initialValues`
changes; the effect calls `resetForm`, whose payload sets `isSubmitting` false and
`submitCount` 0 (`:386`). The button is enabled again while the request runs.

Repro, test "a reinitialize clears isSubmitting while onSubmit is in flight":

```
not ok 10 - bug 8: a reinitialize clears isSubmitting while onSubmit is in flight
  error: onSubmit is in flight, but isSubmitting is false
```

Same on both Reacts, StrictMode on and off.

Upstream: not reported in this form. Related, open: formik#3067 (a `submittedCount` that
survives).

### Fixes tried in the model

`Fixes` in `Formik.tla`, each checked with the invariant of its bug: `latest` (ignore the
answer of a validation that is not the newest; clear `isValidating` when the last one
ends) for 1 and 2; `live` (handlers read `stateRef.current`) for 3 and 4; `count`
(clear `isSubmitting` when the last submit ends) for 5; `validated` (`onSubmit` gets the
validated values) for 6; `epoch` (a reset drops answers of runs that began before it and
keeps the flags of runs in flight) for 7 and 8. `FormikFixed.tla` has all of them.

## Not modelled

Touched and status; the field registry and field-level `validate`; `validationSchema`
(Yup); `validateField`; `validateOnMount`; `FieldArray`, `Field`, `FastField`, `connect`,
`withFormik`; `onReset` (including an async one); `isValid` and `dirty`; `initialErrors`,
`initialTouched`, `initialStatus` changing; `setSubmitting` and a synchronous `onSubmit`
(which never clears `isSubmitting`); errors thrown by `validate` or `onSubmit`; DOM events
(a text input is a toggle between 0 and 1); `<Formik innerRef>`. A synchronous `validate`
still goes through promises in the source; the model treats every validation as async. The
unmount scenario checks the `isMounted` guards of validate and submit only: `onSubmit`
still runs after the form unmounted if the validation passes, and that is not claimed as a
bug. The model has one `useFormik` instance; `world.seen` stands in for the ref that
`useEventCallback` fills (React.tla issue
[#101](https://github.com/soasme/React.tla/issues/101)).

React.tla gaps: 1 issue filed, [#101](https://github.com/soasme/React.tla/issues/101)
(a closure cannot keep the world as it was at its render). Related, already open: #75
(order of tasks) and #83 (an event before the passive effects of a commit: the unmount
scenario counts a dispatch as late only after `close`).

## Rerun

```sh
node tests/models.mjs                      # CI's check, includes Formik and FormikFixed
cd examples/formik && ./run-models.sh
(cd react-18 && npm install && npm test)
(cd react-19 && npm install && npm test)
```

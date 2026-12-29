// Replays the counterexamples of Formik.tla against the published formik
// with real React. Run from react-18/ or react-19/ (npm test).
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const require = createRequire(process.cwd() + '/');
const { JSDOM } = require('jsdom');
const { window } = new JSDOM('<!doctype html><body></body>');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import(pathToFileURL(require.resolve('react')).href);
const { createRoot } = await import(pathToFileURL(require.resolve('react-dom/client')).href);
const { useFormik } = await import(pathToFileURL(require.resolve('formik')).href);
const { createElement: h, act, StrictMode } = React;
console.log(`react ${React.version}, formik ${require('formik/package.json').version}`);

// One form per test. `validate` and `onSubmit` return promises that the test
// settles by hand; `validations` and `submits` list the calls in order.
function setup({ strict, init = { a: '', b: '' } }) {
  const validations = [];
  const submits = [];
  const ctl = { bag: null };
  // The model's async validate: a field is invalid while it is empty.
  const errorsOf = (v) => ({ ...(v.a ? {} : { a: 'required' }), ...(v.b ? {} : { b: 'required' }) });
  const validate = (values) => new Promise((resolve) => validations.push({ values, resolve: () => resolve(errorsOf(values)) }));
  const onSubmit = (values) => new Promise((resolve) => submits.push({ values, resolve }));

  function Form({ init }) {
    const f = useFormik({ initialValues: init, enableReinitialize: true, validate, onSubmit });
    ctl.bag = f;
    return h('div', null,
      h('input', { id: 'a', name: 'a', value: f.values.a, onChange: f.handleChange, onBlur: f.handleBlur }),
      h('input', { id: 'b', name: 'b', value: f.values.b, onChange: f.handleChange, onBlur: f.handleBlur }),
      // two setFieldValue calls in one handler
      h('button', { id: 'fill', type: 'button', onClick: () => { f.setFieldValue('a', 'x'); f.setFieldValue('b', 'y'); } }),
      // two functional setValues calls in one handler
      h('button', { id: 'fillFn', type: 'button', onClick: () => {
        f.setValues((v) => ({ ...v, a: 'x' }), false);
        f.setValues((v) => ({ ...v, b: 'y' }), false);
      } }),
      h('pre', { id: 'out' }, JSON.stringify({
        values: f.values, errors: f.errors, isSubmitting: f.isSubmitting,
        isValidating: f.isValidating, submitCount: f.submitCount,
      })));
  }

  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);
  const render = (init) => act(() => root.render(strict ? h(StrictMode, null, h(Form, { init })) : h(Form, { init })));
  const shown = () => JSON.parse(container.querySelector('#out').textContent);
  const type = (id, value) => act(() => {
    const input = container.querySelector('#' + id);
    Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set.call(input, value);
    input.dispatchEvent(new window.Event('input', { bubbles: true }));
  });
  const click = (id) => act(() => container.querySelector('#' + id).click());
  // Lets one pending validation or submission answer.
  const answer = (list, i) => act(async () => { list[i].resolve(); });
  return { ctl, validations, submits, render: () => render(init), rerender: render, shown, type, click, answer, init };
}

for (const strict of [false, true]) {
  const label = strict ? ' (StrictMode)' : '';

  // Bug 1. Two validations are in flight and the older answer arrives last.
  // `validateFormWithHighPriority` dispatches SET_ERRORS with whatever answers last.
  test('bug 1: an old validation answer replaces a newer one' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await t.type('a', '');       // validation 0: a is empty, so it will answer "a required"
    await t.type('a', 'z');      // validation 1: a is filled, so it will answer no errors
    const v = t.validations;
    await t.answer(v, 1);        // the newer answer arrives first
    await t.answer(v, 0);        // the older answer arrives last
    assert.equal(t.shown().values.a, 'z');
    assert.deepEqual(t.shown().errors, {}, 'a is filled, yet it shows ' + JSON.stringify(t.shown().errors));
  });

  // Control for bug 1: the same two validations, answered in the order they started.
  test('control: answers in order leave the newer one in place' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await t.type('a', '');
    await t.type('a', 'z');
    await t.answer(t.validations, 0);
    await t.answer(t.validations, 1);
    assert.deepEqual(t.shown().errors, {});
    assert.equal(t.shown().isValidating, false);
  });

  // Bug 2. isValidating is a boolean: the first answer clears it.
  test('bug 2: isValidating is false while a validation is in flight' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await t.type('a', '');
    await t.type('a', 'z');
    await t.answer(t.validations, 0);   // one of two answers
    assert.equal(t.validations.length, 2);
    assert.equal(t.shown().isValidating, true, 'a validation is still in flight, but isValidating is false');
  });

  // Bug 3. Two setFieldValue calls in one handler: the second validates
  // `state.values` of the last render, without the first.
  test('bug 3: setFieldValue twice in one handler validates stale values' + label, async () => {
    const t = setup({ strict });
    await t.render();
    await t.click('fill');
    await t.answer(t.validations, 0);
    await t.answer(t.validations, 1);
    assert.deepEqual(t.shown().values, { a: 'x', b: 'y' });
    assert.deepEqual(t.shown().errors, {}, 'both fields are filled, yet it shows ' + JSON.stringify(t.shown().errors));
  });

  // Bug 4. setValues(fn) twice in one handler: the second fn gets the last render's values.
  test('bug 4: setValues(fn) twice in one handler loses the first update' + label, async () => {
    const t = setup({ strict });
    await t.render();
    await t.click('fillFn');
    assert.deepEqual(t.shown().values, { a: 'x', b: 'y' });
  });

  // Bug 5. isSubmitting is a boolean: the first submit to end clears it.
  test('bug 5: isSubmitting is false while a submit is in flight' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await act(async () => { t.ctl.bag.submitForm(); });
    await act(async () => { t.ctl.bag.submitForm(); });     // a second trigger, such as autosave
    await t.answer(t.validations, 0);
    await t.answer(t.validations, 1);
    assert.equal(t.submits.length, 2);
    await t.answer(t.submits, 0);                          // the first onSubmit finishes
    assert.equal(t.shown().isSubmitting, true, 'the second onSubmit is in flight, but isSubmitting is false');
  });

  // Bug 5, the model's order: the first submit fails validation and clears isSubmitting
  // while the second one is still validating.
  test('bug 5 (second order): a failed submit clears isSubmitting of one still validating' + label, async () => {
    const t = setup({ strict });                           // both fields empty: invalid
    await t.render();
    await act(async () => { t.ctl.bag.submitForm(); });
    await act(async () => { t.ctl.bag.submitForm(); });
    await t.answer(t.validations, 0);                      // SUBMIT_FAILURE for the first
    assert.equal(t.validations.length, 2);
    assert.equal(t.shown().isSubmitting, true, 'the second submit is still validating, but isSubmitting is false');
  });

  // Bug 6. onSubmit gets `state.values` after the validation, not the values that were validated.
  test('bug 6: onSubmit gets values that were not validated' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await act(async () => { t.ctl.bag.submitForm(); });    // validation 0 is of { a: 'x', b: 'y' }
    await t.type('a', '');                                 // the user clears a; validation 1
    await t.answer(t.validations, 0);                      // validation 0 passes
    assert.equal(t.submits.length, 1);
    assert.notEqual(t.submits[0].values.a, '', 'onSubmit got ' + JSON.stringify(t.submits[0].values) + ', which fails validation');
  });

  // Bug 7. A reinitialize resets the form, and then the answer of a validation of the old values lands.
  test('bug 7: an old validation answer lands on a reinitialized form' + label, async () => {
    const t = setup({ strict });
    await t.render();
    await t.type('a', 'q');                                // validation 0 of { a: 'q', b: '' } will say "b required"
    await t.rerender({ a: 'x', b: 'y' });                  // the server data arrives: reinitialize
    assert.deepEqual(t.shown().values, { a: 'x', b: 'y' });
    await t.answer(t.validations, 0);
    assert.deepEqual(t.shown().errors, {}, 'a pristine form shows ' + JSON.stringify(t.shown().errors));
  });

  // Bug 8. A reinitialize clears isSubmitting and submitCount while onSubmit is in flight.
  test('bug 8: a reinitialize clears isSubmitting while onSubmit is in flight' + label, async () => {
    const t = setup({ strict, init: { a: 'x', b: 'y' } });
    await t.render();
    await act(async () => { t.ctl.bag.submitForm(); });
    await t.answer(t.validations, 0);
    assert.equal(t.submits.length, 1);
    assert.equal(t.shown().isSubmitting, true);
    await t.rerender({ a: 'x2', b: 'y' });                 // initialValues change
    assert.equal(t.shown().isSubmitting, true, 'onSubmit is in flight, but isSubmitting is false');
  });
}

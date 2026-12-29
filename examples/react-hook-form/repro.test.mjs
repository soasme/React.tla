// Replays the counterexamples of FormState.tla against the published
// react-hook-form with real React. Run from react-18/ or react-19/ (npm test).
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
const { useForm } = await import(pathToFileURL(require.resolve('react-hook-form')).href);
const { createElement: h, act, StrictMode } = React;
console.log(`react ${React.version}, react-hook-form ${require('react-hook-form/package.json').version}`);

// A promise the test settles by hand.
const deferred = () => { let resolve; const promise = new Promise((r) => (resolve = r)); return { promise, resolve }; };

async function mount(Form, strict) {
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);
  await act(() => root.render(strict ? h(StrictMode, null, h(Form)) : h(Form)));
  return container;
}

for (const strict of [false, true]) {
  const label = strict ? ' (StrictMode)' : '';

  // Bug 1. Two handleSubmit calls overlap (the button is not disabled, or the
  // form autosaves). When the first onValid settles, isSubmitting is false
  // while the second is still running.
  test('isSubmitting stays true while a second submit is running' + label, async () => {
    const calls = [];
    function Form() {
      const { handleSubmit, formState: { isSubmitting } } = useForm();
      const onValid = () => { const d = deferred(); calls.push(d); return d.promise; };
      return h('button', { onClick: handleSubmit(onValid) }, isSubmitting ? 'submitting' : 'idle');
    }
    const c = await mount(Form, strict);
    const button = c.querySelector('button');
    await act(async () => button.click());
    await act(async () => button.click());
    assert.equal(calls.length, 2, 'two onValid calls are in flight');
    assert.equal(button.textContent, 'submitting');
    await act(async () => calls[0].resolve());
    // The second submit has not finished.
    assert.equal(button.textContent, 'submitting', 'second submit is still running');
  });

  // Bug 2. Two field validations overlap. When the first settles,
  // isValidating is false while the second is still running.
  test('isValidating stays true while a second validation is running' + label, async () => {
    const calls = [];
    function Form() {
      const { register, formState: { isValidating } } = useForm({ mode: 'onChange' });
      const validate = () => { const d = deferred(); calls.push(d); return d.promise; };
      return h('div', null,
        h('input', register('name', { validate })),
        h('p', null, isValidating ? 'validating' : 'idle'));
    }
    const c = await mount(Form, strict);
    const input = c.querySelector('input');
    const p = c.querySelector('p');
    const type = (value) => act(async () => {
      Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set.call(input, value);
      input.dispatchEvent(new window.Event('input', { bubbles: true }));
    });
    await type('a');
    await type('ab');
    assert.equal(calls.length, 2, 'two validations are in flight');
    assert.equal(p.textContent, 'validating');
    await act(async () => calls[0].resolve(true));
    assert.equal(p.textContent, 'validating', 'second validation is still running');
  });
}

// Replays the counterexamples of ../*.tla on the published react-transition-group
// 4.4.5 and real React. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test repro.test.mjs
//
// A test fails when the library breaks its invariant. Tests 1, 1b, 2 and 3
// reproduce the two class-name bugs of the models, on React 18 and 19. Test 4
// fails only on React 19 and is not from a model. The last four are controls:
// the same code with the props the models found no bug in. STRICT=1 renders
// inside <StrictMode>.
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');

const { window } = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/' });
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true, Element: window.Element });
// React 18 warns about findDOMNode in StrictMode, and about act in places; the tests read the DOM.
console.error = () => {};

const React = require('react');
const { createRoot } = require('react-dom/client');
const { CSSTransition, TransitionGroup } = require('react-transition-group');
const { createElement: h, act, StrictMode } = React;
console.log(`react ${React.version}, react-transition-group ${require('react-transition-group/package.json').version}`);

const T = 40; // the `timeout` of every transition, in ms
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const tick = (ms) => act(() => sleep(ms));
const strict = process.env.STRICT === '1';

async function mount() {
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  return {
    container,
    show: (el) => act(() => root.render(strict ? h(StrictMode, null, el) : el)),
    unmount: () => act(() => root.unmount()),
  };
}
const classes = (container, sel = 'div') => [...container.querySelector(sel).classList].sort();

// One <CSSTransition> around a <div>. nodeRef keeps it working on React 19.
function single(app, inProp, props = {}) {
  const nodeRef = (app.nodeRef ??= { current: null });
  return h(CSSTransition, { in: inProp, timeout: T, classNames: 'f', nodeRef, ...props },
           h('div', { ref: nodeRef }, 'x'));
}

// ---- the bugs ------------------------------------------------------------

test('1. enter={false}: an exit that is cut short by `in` leaves the exit classes', async () => {
  // CSSTransition.tla, Enter = FALSE StartIn = TRUE: in, out, in again during the exit.
  const app = await mount();
  const p = { enter: false };
  await app.show(single(app, true, p));
  await app.show(single(app, false, p));          // exit, exit-active
  await tick(T / 4);
  await app.show(single(app, true, p));           // back in, before the exit ended
  await tick(T * 3);
  const got = classes(app.container);
  await app.unmount();
  assert.deepEqual(got, ['f-enter-done']);
});

test('1b. enter={false}: after a whole exit, in again has both exit-done and enter-done', async () => {
  const app = await mount();
  const p = { enter: false };
  await app.show(single(app, true, p));
  await app.show(single(app, false, p));
  await tick(T * 3);                              // f-exit-done
  await app.show(single(app, true, p));
  await tick(T * 3);
  const got = classes(app.container);
  await app.unmount();
  assert.deepEqual(got, ['f-enter-done']);
});

test('2. exit={false}: an enter that is cut short by `in` leaves the enter classes', async () => {
  // CSSTransition.tla, Exit = FALSE StartIn = TRUE: out, in, out again during the enter.
  const app = await mount();
  const p = { exit: false };
  await app.show(single(app, true, p));
  await app.show(single(app, false, p));          // exit-done at once
  await app.show(single(app, true, p));           // enter, enter-active
  await tick(T / 4);
  await app.show(single(app, false, p));          // out again, before the enter ended
  await tick(T * 3);
  const got = classes(app.container);
  await app.unmount();
  assert.deepEqual(got, ['f-exit-done']);
});

test('3. the same as 1 for a child of <TransitionGroup enter={false}>', async () => {
  const app = await mount();
  const nodeRef = { current: null };
  const group = (on) => h(TransitionGroup, { component: 'ul', enter: false },
    on ? [h(CSSTransition, { key: 'a', timeout: T, classNames: 'f', nodeRef }, h('li', { ref: nodeRef }, 'a'))] : []);
  await app.show(group(true));
  await app.show(group(false));
  await tick(T / 4);
  await app.show(group(true));
  await tick(T * 3);
  const got = classes(app.container, 'li');
  await app.unmount();
  assert.deepEqual(got, ['f-enter-done']);
});

test('4. React 19: <CSSTransition> without nodeRef calls ReactDOM.findDOMNode, which React 19 removed', async () => {
  // Not found by the model: React.tla has no findDOMNode, and no DOM node to find.
  const app = await mount();
  const el = (i) => h(CSSTransition, { in: i, timeout: T, classNames: 'f' }, h('div', null, 'x'));
  let error = null;
  try {
    await app.show(el(true));
    await app.show(el(false));                    // performExit reads the node
    await tick(T * 3);
  } catch (e) {
    error = e.message;
  }
  try { await app.unmount(); } catch {}
  assert.equal(error, null);
});

// ---- controls: no violation in the models --------------------------------

test('control: enter and exit on, any toggling ends with enter-done only', async () => {
  const app = await mount();
  await app.show(single(app, true));
  for (const [inProp, wait] of [[false, 10], [true, 10], [false, 60], [true, 5], [false, 5], [true, 0]]) {
    await app.show(single(app, inProp));
    if (wait) await tick(wait);
  }
  await tick(T * 3);
  const got = classes(app.container);
  await app.unmount();
  assert.deepEqual(got, ['f-enter-done']);
});

test('control: unmountOnExit ends with the node gone, and back with enter-done', async () => {
  const app = await mount();
  const p = { unmountOnExit: true };
  await app.show(single(app, true, p));
  await app.show(single(app, false, p));
  await tick(T * 3);
  const gone = app.container.querySelector('div') === null;
  await app.show(single(app, true, p));
  await tick(T * 3);
  const got = classes(app.container);
  await app.unmount();
  assert.deepEqual({ gone, got }, { gone: true, got: ['f-enter-done'] });
});

test('control: a callback does not run after unmount', async () => {
  const app = await mount();
  const calls = [];
  const p = { onEntered: () => calls.push('entered') };
  await app.show(single(app, false, p));
  await app.show(single(app, true, p));
  await app.unmount();
  await sleep(T * 3);
  assert.deepEqual(calls, []);
});

test('control: <TransitionGroup> children added, removed and added again end as the parent says', async () => {
  const app = await mount();
  const refs = { a: { current: null }, b: { current: null } };
  const group = (keys) => h(TransitionGroup, { component: 'ul' },
    keys.map((k) => h(CSSTransition, { key: k, timeout: T, classNames: 'f', nodeRef: refs[k] }, h('li', { ref: refs[k] }, k))));
  await app.show(group(['a']));
  const steps = [[['a', 'b'], 5], [['b'], 10], [['a', 'b'], 5], [['a'], 60], [['a', 'b'], 0], [['b'], 0]];
  for (const [keys, wait] of steps) {
    await app.show(group(keys));
    if (wait) await tick(wait);
  }
  await tick(T * 4);
  const shown = [...app.container.querySelectorAll('li')].map((l) => `${l.textContent}:${[...l.classList].join(' ')}`);
  await app.unmount();
  assert.deepEqual(shown, ['b:f-enter-done']);
});

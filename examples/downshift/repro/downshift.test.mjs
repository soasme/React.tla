// Replays the counterexamples of ../*.tla on the published downshift 9.7.7 in
// real React. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test downshift.test.mjs
//
// A test fails when the library breaks its invariant, so a failing test is a
// bug that reproduced. Each bug has a control: the same page without the one
// step that matters, which passes. STRICT=1 renders inside <StrictMode>.
import assert from 'node:assert/strict';
import test, { afterEach } from 'node:test';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');

const { window } = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/' });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  Element: window.Element, HTMLElement: window.HTMLElement, innerWidth: 1024, innerHeight: 768,
});
const errors = [];
console.error = (...a) => errors.push(a); // React logs the errors it rethrows; the tests read the DOM

const React = require('react');
const { createRoot } = require('react-dom/client');
const { useCombobox, useSelect } = require('downshift');
const { createElement: h, act, useState, StrictMode } = React;
console.log(`react ${React.version}, downshift ${JSON.parse(readFileSync(resolve(dir, 'node_modules/downshift/package.json'), 'utf8')).version}`);

const strict = process.env.STRICT === '1';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const statusDiv = () => document.getElementById('a11y-status-message');

const mounted = [];
afterEach(async () => {            // a failed assertion must not leave its page behind
  for (const { root, container } of mounted.splice(0)) {
    await act(() => root.unmount());
    container.remove();
  }
});
async function mount(element) {
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  mounted.push({ root, container });
  const wrap = (el) => (strict ? h(StrictMode, null, el) : el);
  await act(() => root.render(wrap(element)));
  return { container, render: (el) => act(() => root.render(wrap(el))), unmount: () => act(() => root.unmount()).then(() => mounted.splice(mounted.findIndex((m) => m.root === root), 1)) };
}
const key = (el, k) =>
  act(() => { el.dispatchEvent(new window.KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true })); });
const click = (el) => act(() => { el.click(); });
const mouse = (el, type, init = {}) =>
  act(() => { el.dispatchEvent(new window.MouseEvent(type, { bubbles: true, ...init })); });

// ---- bug 1: itemToKey is called with null ---------------------------------
// ComboboxControlled.tla, StrictKey = TRUE. The README's example of itemToKey.
const people = [{ id: 1, name: 'ann' }, { id: 2, name: 'bob' }];
function Controlled({ itemToKey }) {
  const [sel, setSel] = useState(null);
  const c = useCombobox({
    items: people, selectedItem: sel, itemToKey, itemToString: (i) => (i ? i.name : ''),
    onSelectedItemChange: ({ selectedItem }) => setSel(selectedItem),
  });
  return h('div', null,
    h('input', c.getInputProps()),
    h('ul', c.getMenuProps(), c.isOpen && people.map((p, i) => h('li', { key: p.id, ...c.getItemProps({ item: p, index: i }) }, p.name))),
    h('button', c.getToggleButtonProps(), 'open'));
}
async function pickFirst(itemToKey) {
  const app = await mount(h(Controlled, { itemToKey }));
  await click(app.container.querySelector('button'));
  await click(app.container.querySelector('li'));
  return app;
}
test('1. a controlled selectedItem that starts as null makes the hook call itemToKey(null)', async () => {
  const app = await pickFirst((item) => item.id).catch((e) => assert.fail(`picking an item threw: ${e.message}`));
  assert.equal(app.container.querySelector('input').value, 'ann');
});
test('1 control: itemToKey that accepts null', async () => {
  const app = await pickFirst((item) => item?.id);
  assert.equal(app.container.querySelector('input').value, 'ann');
});

// ---- bugs 2 and 3: one debounced status message for the whole page ---------
// A11yStatus.tla. Combobox A is opened, and 200 ms are not up when something
// else happens to the page.
function Box({ name }) {
  const c = useCombobox({ items: ['x', 'y'], getA11yStatusMessage: ({ isOpen }) => `${name} ${isOpen ? 'open' : 'closed'}` });
  return h('div', null, h('input', c.getInputProps()), h('ul', c.getMenuProps()),
    h('button', { ...c.getToggleButtonProps(), id: `toggle-${name}` }, 't'));
}
const Page = ({ showB }) => h('div', null, h('main', null, h(Box, { name: 'A' })), showB ? h(Box, { name: 'B' }) : null);
async function settle() { await sleep(700); statusDiv()?.remove(); }

test('2. unmounting combobox B throws away the status message that combobox A asked for', async () => {
  await settle();
  const app = await mount(h(Page, { showB: true }));
  await click(document.getElementById('toggle-A'));      // A: "A open", due in 200 ms
  await app.render(h(Page, { showB: false }));            // B unmounts: cancel() of the shared debounce
  await act(() => sleep(400));
  assert.equal(statusDiv()?.textContent, 'A open');
  await app.unmount();
});
test('2 control: B stays mounted', async () => {
  await settle();
  const app = await mount(h(Page, { showB: true }));
  await click(document.getElementById('toggle-A'));
  await act(() => sleep(400));
  assert.equal(statusDiv()?.textContent, 'A open');
  await app.unmount();
});
test('3. mounting combobox B inside <StrictMode> throws away the message of A (development only)', async (t) => {
  if (!strict) return t.skip('only StrictMode replays the cleanup of a mount');
  await settle();
  const app = await mount(h(Page, { showB: false }));
  await click(document.getElementById('toggle-A'));
  await app.render(h(Page, { showB: true }));             // B mounts: StrictMode runs its cleanup
  await act(() => sleep(400));
  assert.equal(statusDiv()?.textContent, 'A open');
  await app.unmount();
});

// ---- bug 4: the status div comes back after the last combobox is gone -------
test('4. a status div is left in the page after the only combobox unmounted', async () => {
  await settle();
  const app = await mount(h(Page, { showB: false }));
  await click(document.getElementById('toggle-A'));
  await act(() => sleep(300));                            // announced; the 500 ms clear is pending
  assert.equal(statusDiv()?.textContent, 'A open');
  await app.unmount();                                    // cleanupStatusDiv removes the div
  assert.equal(statusDiv(), null);
  await sleep(700);                                       // ... and the clear timer builds it again
  assert.equal(statusDiv(), null, 'an empty aria-live region is left in <body>');
});
test('4 control: the clear timer has run before the unmount', async () => {
  await settle();
  const app = await mount(h(Page, { showB: false }));
  await click(document.getElementById('toggle-A'));
  await act(() => sleep(900));
  await app.unmount();
  await sleep(700);
  assert.equal(statusDiv(), null);
});

// ---- bug 5: useSelect marks the selected option by identity -----------------
// SelectTypeahead.tla, SelectedItemIsMarked.
function Select({ items, initial }) {
  const c = useSelect({
    items, itemToKey: (i) => i.id, itemToString: (i) => (i ? i.name : ''),
    initialSelectedItem: initial, scrollIntoView: () => {},
  });
  return h('div', null,
    h('button', c.getToggleButtonProps(), 'open'),
    h('ul', c.getMenuProps(), c.isOpen && items.map((it, i) => h('li', { key: it.id, ...c.getItemProps({ item: it, index: i }) }, it.name))));
}
const fruit = () => [{ id: 1, name: 'apple' }, { id: 2, name: 'banana' }];
const ariaSelected = (app) => [...app.container.querySelectorAll('li')].map((li) => li.getAttribute('aria-selected'));
test('5. after the items are fetched again, the selected option is not aria-selected', async () => {
  const items = fruit();
  const app = await mount(h(Select, { items, initial: items[1] }));
  await app.render(h(Select, { items: fruit(), initial: items[1] }));   // new objects, same ids
  await click(app.container.querySelector('button'));
  assert.deepEqual(ariaSelected(app), ['false', 'true']);
});
test('5 control: the items are the objects that were selected from', async () => {
  const items = fruit();
  const app = await mount(h(Select, { items, initial: items[1] }));
  await click(app.container.querySelector('button'));
  assert.deepEqual(ariaSelected(app), ['false', 'true']);
});

// ---- bug 6: typeahead skips the last item when nothing is highlighted -------
function Typeahead() {
  const items = ['Avocado', 'Cherry', 'Banana'];
  const c = useSelect({ items, scrollIntoView: () => {} });
  return h('div', null,
    h('button', c.getToggleButtonProps(), 'open'),
    h('ul', c.getMenuProps(), c.isOpen && items.map((it, i) => h('li', { key: it, ...c.getItemProps({ item: it, index: i }) }, it))),
    h('output', null, String(c.highlightedIndex)));
}
async function typeBa({ leave }) {
  const app = await mount(h(Typeahead));
  const button = app.container.querySelector('button');
  await click(button);
  await key(button, 'b');
  assert.equal(app.container.querySelector('output').textContent, '2');           // Banana
  if (leave) await mouse(app.container.querySelector('ul'), 'mouseout', { relatedTarget: document.body });
  await key(button, 'a');                                                         // keysSoFar = "ba"
  const hl = app.container.querySelector('output').textContent;
  await app.unmount();
  return hl;
}
test('6. "b", the mouse leaves the menu, "a": the item that starts with "ba" is not highlighted', async () => {
  assert.equal(await typeBa({ leave: true }), '2');
});
test('6 control: "b" then "a" without the mouse leaving', async () => {
  assert.equal(await typeBa({ leave: false }), '2');
});

// ---- bug 7: a mouse move over a disabled item blocks the next keyboard scroll
// ComboboxHighlight.tla, KeyboardHighlightScrolls.
const letters = ['a', 'b', 'c'];
function Scroll({ calls }) {
  const c = useCombobox({
    items: letters, isItemDisabled: (it) => it === 'b',
    scrollIntoView: (node) => calls.push(node.textContent),
  });
  return h('div', null, h('input', c.getInputProps()),
    h('ul', c.getMenuProps(), c.isOpen && letters.map((it, i) => h('li', { key: it, ...c.getItemProps({ item: it, index: i }) }, it))),
    h('button', c.getToggleButtonProps(), 't'));
}
async function arrowDownAfter({ hoverDisabled }) {
  const calls = [];
  const app = await mount(h(Scroll, { calls }));
  const input = app.container.querySelector('input');
  await click(app.container.querySelector('button'));                              // open, nothing highlighted
  if (hoverDisabled) await mouse(app.container.querySelectorAll('li')[1], 'mousemove');
  await key(input, 'ArrowDown');                                                   // highlights "a"
  await app.unmount();
  return calls;
}
test('7. ArrowDown after the mouse moved over a disabled item does not scroll', async () => {
  assert.deepEqual(await arrowDownAfter({ hoverDisabled: true }), ['a']);
});
test('7 control: ArrowDown without the mouse move', async () => {
  assert.deepEqual(await arrowDownAfter({ hoverDisabled: false }), ['a']);
});

// ---- bug 8: highlightedIndex outlives the item ------------------------------
// ComboboxHighlight.tla, HighlightIsAnItem.
function Shrinking({ items }) {
  const c = useCombobox({ items, scrollIntoView: () => {} });
  return h('div', null, h('input', c.getInputProps()),
    h('ul', c.getMenuProps(), c.isOpen && items.map((it, i) => h('li', { key: it, ...c.getItemProps({ item: it, index: i }) }, it))));
}
async function shrinkAfterDowns(downs) {
  const app = await mount(h(Shrinking, { items: ['a', 'b', 'c', 'd'] }));
  const input = app.container.querySelector('input');
  for (let i = 0; i < downs; i++) await key(input, 'ArrowDown');
  await app.render(h(Shrinking, { items: ['a'] }));
  const id = input.getAttribute('aria-activedescendant');
  const found = id === '' || document.getElementById(id) !== null;
  await app.unmount();
  return { id, found };
}
test('8. the list shrinks under a highlighted item: aria-activedescendant names an item that is gone', async () => {
  const r = await shrinkAfterDowns(4);
  assert.ok(r.found, `aria-activedescendant="${r.id}" matches no element`);
});
test('8 control: the highlighted item is still there', async () => {
  const r = await shrinkAfterDowns(1);
  assert.ok(r.found, `aria-activedescendant="${r.id}" matches no element`);
});

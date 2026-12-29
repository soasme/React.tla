// Replays the counterexamples of ../Cmdk.tla on the published cmdk 1.1.1 in real
// React. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test cmdk.test.mjs
//
// A test fails when the library breaks its invariant, so a failing test is a
// bug that reproduced. Each bug has a control that passes. STRICT=1 renders
// inside <StrictMode>.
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
  Element: window.Element, HTMLElement: window.HTMLElement, Event: window.Event,
  getComputedStyle: window.getComputedStyle, Node: window.Node, MutationObserver: window.MutationObserver, EventTarget: window.EventTarget,
  CustomEvent: window.CustomEvent, NodeFilter: window.NodeFilter, FocusEvent: window.FocusEvent, KeyboardEvent: window.KeyboardEvent, MouseEvent: window.MouseEvent,
});
window.HTMLElement.prototype.scrollIntoView = function () {};
globalThis.ResizeObserver = class { observe() {} unobserve() {} disconnect() {} };
globalThis.requestAnimationFrame = (f) => setTimeout(f, 0);
globalThis.cancelAnimationFrame = clearTimeout;

// A spy on Map.prototype.set: it finds the Map that cmdk keeps as allGroups
// (group id -> Set of item ids), which the library does not expose.
const groupMaps = [];
const mapSet = Map.prototype.set;
Map.prototype.set = function (k, v) {
  if (v instanceof Set && typeof k === 'string' && k.startsWith('radix-') && !groupMaps.includes(this)) groupMaps.push(this);
  return mapSet.call(this, k, v);
};

const React = require('react');
const { createRoot } = require('react-dom/client');
const { Command } = require('cmdk');
const { createElement: h, act, useState, StrictMode } = React;
console.log(`react ${React.version}, cmdk ${JSON.parse(readFileSync(resolve(dir, 'node_modules/cmdk/package.json'), 'utf8')).version}`);

const strict = process.env.STRICT === '1';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const mounted = [];
afterEach(async () => {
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
  await act(() => root.render(strict ? h(StrictMode, null, element) : element));
  return container;
}
const items = (c) => [...c.querySelectorAll('[cmdk-item]')];
const selected = (c) => items(c).filter((i) => i.getAttribute('aria-selected') === 'true').map((i) => i.getAttribute('data-value'));
const shown = (c) => items(c).map((i) => i.getAttribute('data-value'));
const activeDescendant = (c) => c.querySelector('[cmdk-input]').getAttribute('aria-activedescendant');
const hover = (el) => act(() => { el.dispatchEvent(new window.MouseEvent('pointermove', { bubbles: true })); });
const click = (el) => act(() => { el.click(); });
const type = (input, value) => act(() => {
  Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set.call(input, value);
  input.dispatchEvent(new window.Event('input', { bubbles: true }));
});
const press = (el, key) => act(() => {
  el.dispatchEvent(new window.KeyboardEvent('keydown', { key, bubbles: true, cancelable: true }));
});

const Item = (v, children = v) => h(Command.Item, { key: v, value: v }, children);

// ---- bug 1: the selected item is lost when the items are replaced -----------
// Cmdk.tla, SomethingSelected, Events = {"swap"}. cmdk's item cleanup does
// schedule(4, fn), and the Map keeps one fn for 4, the last item's. It asks
// whether the removed item was the selected one, and only the last one asks.
function Swap({ to = ['d', 'e', 'f'] }) {
  const [keys, setKeys] = useState(['a', 'b', 'c']);
  return h('div', null,
    h('button', { onClick: () => setKeys(to) }, 'swap'),
    h(Command, { shouldFilter: false },
      h(Command.Input), h(Command.List, null, keys.map((k) => Item(k)))));
}
test('1: replacing the items leaves one selected', async () => {
  const c = await mount(h(Swap, {}));
  assert.deepEqual(selected(c), ['a']);
  await click(c.querySelector('button'));
  await sleep(10);
  assert.equal(selected(c).length, 1, `shown ${shown(c)}, selected ${selected(c)}`);
});
test('1 control: only the selected item is removed', async () => {
  const c = await mount(h(Swap, { to: ['b', 'c'] }));
  assert.deepEqual(selected(c), ['a']);
  await click(c.querySelector('button'));
  await sleep(10);
  assert.equal(selected(c).length, 1);
});

// ---- bug 2: the selected item's value changes -----------------------------
// Cmdk.tla, SomethingSelected, Events = {"rename"}. state.value keeps the old
// value, nothing is selected, and nothing selects the first item.
function Rename({ rename }) {
  const [v, setV] = useState('a');
  return h('div', null,
    h('button', { onClick: () => setV(rename ? 'x' : 'a') }, 'rename'),
    h(Command, null, h(Command.Input),
      h(Command.List, null, h(Command.Item, { value: v }, v), h(Command.Item, { value: 'b' }, 'b'))));
}
test('2: renaming the selected item leaves one selected', async () => {
  const c = await mount(h(Rename, { rename: true }));
  assert.deepEqual(selected(c), ['a']);
  await click(c.querySelector('button'));
  await sleep(10);
  assert.equal(selected(c).length, 1, `shown ${shown(c)}, selected ${selected(c)}`);
});
test('2 control: the same render with the value unchanged', async () => {
  const c = await mount(h(Rename, { rename: false }));
  await click(c.querySelector('button'));
  await sleep(10);
  assert.equal(selected(c).length, 1);
});

// ---- bug 3: a controlled value moves without the parent ---------------------
// Cmdk.tla, ControlledShown, Controlled = TRUE, Reject = TRUE.
function Controlled({ accept }) {
  const [value, setValue] = useState('a');
  return h(Command, { value, onValueChange: (v) => { if (accept) setValue(v); } },
    h(Command.Input), h(Command.List, null, Item('a'), Item('b')));
}
test('3: a controlled Command shows the parent\'s value', async () => {
  const c = await mount(h(Controlled, { accept: false }));
  assert.deepEqual(selected(c), ['a']);
  await hover(items(c)[1]);
  assert.deepEqual(selected(c), ['a']);
});
test('3 control: the parent accepts the value', async () => {
  const c = await mount(h(Controlled, { accept: true }));
  await hover(items(c)[1]);
  assert.deepEqual(selected(c), ['b']);
});

// ---- bug 4: onValueChange is not called when uncontrolled -------------------
// Cmdk.tla, CallbackTold, Controlled = FALSE.
function Uncontrolled({ calls, value }) {
  return h(Command, { onValueChange: (v) => calls.push(v), value },
    h(Command.Input), h(Command.List, null, Item('a'), Item('b')));
}
test('4: onValueChange hears of a selection', async () => {
  const calls = [];
  const c = await mount(h(Uncontrolled, { calls }));
  await hover(items(c)[1]);
  assert.deepEqual(selected(c), ['b']);
  assert.deepEqual(calls, ['b']);
});
test('4 control: controlled, the same hover calls it', async () => {
  const calls = [];
  const c = await mount(h(Uncontrolled, { calls, value: 'a' }));
  await hover(items(c)[1]);
  assert.deepEqual(calls, ['b']);
});

// ---- bug 5: aria-activedescendant is empty or one step behind ---------------
// Cmdk.tla, ActiveDescendant. selectedItemId is read in a scheduled function,
// before the DOM has the new aria-selected.
test('5: aria-activedescendant names the selected item on mount', async () => {
  const c = await mount(h(Command, null, h(Command.Input), h(Command.List, null, Item('a'), Item('b'))));
  const el = items(c).find((i) => i.getAttribute('aria-selected') === 'true');
  assert.equal(activeDescendant(c), el.id);
});
test('5: aria-activedescendant names the selected item after a search', async () => {
  const c = await mount(h(Command, null, h(Command.Input), h(Command.List, null, Item('apple'), Item('bean'))));
  await hover(items(c)[0]);          // the pointer made the id right: the control
  assert.equal(activeDescendant(c), items(c)[0].id);
  await type(c.querySelector('input'), 'bean');
  const el = items(c).find((i) => i.getAttribute('aria-selected') === 'true');
  assert.equal(el.getAttribute('data-value'), 'bean');
  assert.equal(activeDescendant(c), el.id);
});
test('5 control: after the pointer moved, the id is right', async () => {
  const c = await mount(h(Command, null, h(Command.Input), h(Command.List, null, Item('a'), Item('b'))));
  await hover(items(c)[1]);
  assert.equal(activeDescendant(c), items(c)[1].id);
});

// ---- bug 6: an item without `value` that mounts during a search never shows --
// Cmdk.tla, MatchesShown, Infer = TRUE. Its value is the textContent of an
// element that is not rendered while the search hides it.
function Late({ withValue }) {
  const [on, setOn] = useState(false);
  return h('div', null,
    h('button', { onClick: () => setOn(true) }, 'load'),
    h(Command, null, h(Command.Input), h(Command.List, null, Item('apple'),
      on && h(Command.Item, withValue ? { value: 'avocado' } : null, h('span', null, 'avocado')))));
}
test('6: an item that loads during a search is shown', async () => {
  const c = await mount(h(Late, { withValue: false }));
  await type(c.querySelector('input'), 'avo');
  await click(c.querySelector('button'));
  await sleep(10);
  assert.deepEqual(shown(c), ['avocado'], `shown ${shown(c)}`);
});
test('6 control: the same item with a value', async () => {
  const c = await mount(h(Late, { withValue: true }));
  await type(c.querySelector('input'), 'avo');
  await click(c.querySelector('button'));
  await sleep(10);
  assert.deepEqual(shown(c), ['avocado']);
});

// ---- bug 7: allGroups keeps the ids of items that unmounted -----------------
// Cmdk.tla, NoGroupLeak. The item's cleanup leaves allGroups.get(groupId) alone.
function Churn({ churn = true }) {
  const [n, setN] = useState(0);
  return h('div', null,
    h('button', { onClick: () => setN(churn ? n + 1 : n) }, 'next'),
    h(Command, null, h(Command.Input),
      h(Command.List, null, h(Command.Group, { heading: 'G', value: 'g' }, Item('x' + n)))));
}
// The ids that the spied Maps hold as allGroups.
const groupIds = () => new Set(groupMaps.flatMap((m) => [...m.values()].flatMap((s) => [...s].filter((x) => typeof x === 'string'))));
async function churn(props) {
  groupMaps.length = 0;
  const c = await mount(h(Churn, props));
  for (let i = 0; i < 5; i++) { await click(c.querySelector('button')); await sleep(5); }
  assert.equal(items(c).length, 1);
  return groupIds();
}
test('7: allGroups holds the mounted items only', async () => {
  const ids = await churn({});
  assert.equal(ids.size, 1, `allGroups holds ${ids.size} ids for 1 mounted item`);
});
test('7 control: the same clicks, and no item unmounts', async () => {
  const ids = await churn({ churn: false });
  assert.equal(ids.size, 1);
});

// ---- bug 8: groups are never sorted (found by reading, not by the model) -----
// sort() looks a group up by `[data-value="<group id>"]`, but the attribute holds
// the group's value or heading, so the lookup finds nothing. Cmdk.tla leaves the
// order of the DOM out.
const groupOrder = (c) => [...c.querySelectorAll('[cmdk-group]')].map((g) => g.getAttribute('data-value'));
test('8: the group with the best item comes first', async () => {
  const c = await mount(h(Command, null, h(Command.Input), h(Command.List, null,
    h(Command.Group, { heading: 'G1', value: 'g1' }, Item('xxaxx')),
    h(Command.Group, { heading: 'G2', value: 'g2' }, Item('a')))));
  await type(c.querySelector('input'), 'a');
  assert.deepEqual(groupOrder(c), ['g2', 'g1']);
});
test('8 control: items outside groups are sorted', async () => {
  const c = await mount(h(Command, null, h(Command.Input), h(Command.List, null, Item('xxaxx'), Item('a'))));
  await type(c.querySelector('input'), 'a');
  assert.deepEqual(shown(c), ['a', 'xxaxx']);
});

// ---- control: Command.Dialog ------------------------------------------------
// Radix unmounts the content on close, so a Command that opens again has a new
// store: the search is empty and the first item is selected. No error is thrown
// by the cleanups that call schedule() on a Command that unmounts.
test('Dialog control: close and open again gives a fresh Command', async () => {
  function Page() {
    const [open, setOpen] = useState(true);
    return h('div', null, h('button', { id: 'toggle', onClick: () => setOpen(!open) }, 'toggle'),
      h(Command.Dialog, { open, onOpenChange: setOpen, label: 'menu' },
        h(Command.Input), h(Command.List, null, Item('apple'), Item('bean'))));
  }
  const c = await mount(h(Page));
  const body = document.body;
  await type(body.querySelector('input'), 'be');
  assert.deepEqual(shown(body), ['bean']);
  await click(c.querySelector('#toggle'));
  assert.equal(body.querySelectorAll('[cmdk-item]').length, 0);
  await click(c.querySelector('#toggle'));
  assert.equal(body.querySelector('input').value, '');
  assert.deepEqual(shown(body), ['apple', 'bean']);
  assert.deepEqual(selected(body), ['apple']);
});

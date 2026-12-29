// Replays the counterexamples of ../Sonner.tla on the published sonner 2.0.8
// and real React, in jsdom. Run it with `npm test` in this directory, or with
// REPRO_DIR=react-18.3.1 (or react-19.3.1) node --test repro.test.mjs
//
// A test fails when sonner breaks its invariant. The last tests are controls:
// behaviour the model says holds. Time is real (toasts live 300 ms, the exit
// animation is sonner's own 200 ms), except where a test says it drives the
// animation frames by hand to put two frames in a known order.
import assert from 'node:assert/strict';
import test from 'node:test';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');

const dom = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/', pretendToBeVisual: true });
const { window } = dom;
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: false });
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
Object.assign(globalThis, { HTMLElement: window.HTMLElement, KeyboardEvent: window.KeyboardEvent });
window.HTMLElement.prototype.setPointerCapture = () => {};   // jsdom has none

// Animation frames: a frame every 16 ms, unless a test takes them over.
const queue = [];
let frames = setInterval(() => frame(), 16);
function frame() {
  const run = queue.splice(0);
  for (const [, cb] of run) cb(performance.now());
}
let rafId = 0;
globalThis.requestAnimationFrame = (cb) => (queue.push([++rafId, cb]), rafId);
globalThis.cancelAnimationFrame = (id) => {
  const k = queue.findIndex(([n]) => n === id);
  if (k >= 0) queue.splice(k, 1);
};
const pauseFrames = () => clearInterval(frames);
const resumeFrames = () => (frames = setInterval(() => frame(), 16));

const React = require('react');
const { createRoot } = require('react-dom/client');
const { toast, Toaster } = await import(pathToFileURL(require.resolve('sonner')).href);
const h = React.createElement;
import { readFileSync } from 'node:fs';
console.log(`react ${React.version}, sonner ${JSON.parse(readFileSync(dir + '/node_modules/sonner/package.json')).version}`);

const strict = process.env.STRICT === '1';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const items = () => [...document.querySelectorAll('[data-sonner-toast]')];
const shown = () => items().filter((e) => e.dataset.removed !== 'true').map((e) => e.textContent);
const until = async (fn, ms = 2000) => {
  for (let t = 0; t < ms; t += 5) {
    if (fn()) return true;
    await sleep(5);
  }
  return false;
};

// Each test gets a fresh Toaster; leftover toasts are dismissed and unmounted.
async function withToaster(props, body) {
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  root.render(strict ? h(React.StrictMode, null, h(Toaster, props)) : h(Toaster, props));
  await sleep(30);
  try {
    await body();
  } finally {
    toast.dismiss();
    await sleep(60);
    root.unmount();
    container.remove();
    resumeFrames();
    await sleep(30);
  }
}

// ---- the bugs --------------------------------------------------------------

test('1a. toast(id) between the two frames of a dismissal is shown', async () => {
  await withToaster({}, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    assert.deepEqual(shown(), ['one']);
    pauseFrames();
    toast.dismiss('x');
    frame();                                      // the store's requestAnimationFrame
    toast('two', { id: 'x', duration: Infinity });
    await sleep(40);                              // the subscriber's setTimeout(0): 'two' is on screen
    frame();                                      // the Toaster's own requestAnimationFrame
    resumeFrames();
    await sleep(500);
    assert.deepEqual(shown(), ['two']);
  });
});

test('1b. toast(id) right after toast.dismiss() is shown', async () => {
  await withToaster({}, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    toast.dismiss();                              // every toast, handed over at once
    toast('two', { id: 'x', duration: Infinity });
    await sleep(600);                             // the real frames of jsdom, 16 ms apart
    assert.deepEqual(shown(), ['two']);
  });
});

test('2. toast(id) while a dismissed toast with that id animates out is shown', async () => {
  await withToaster({}, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    toast.dismiss('x');
    assert.ok(await until(() => items().some((e) => e.dataset.removed === 'true')), 'the toast leaves');
    toast('two', { id: 'x', duration: Infinity });
    await sleep(600);
    assert.deepEqual(shown(), ['two']);
  });
});

test('3. toast(id) while an auto-closing toast with that id animates out is shown', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one', { id: 'x' });
    assert.ok(await until(() => items().some((e) => e.dataset.removed === 'true')), 'the toast closes itself');
    toast('two', { id: 'x', duration: Infinity });
    await sleep(600);
    assert.deepEqual(shown(), ['two']);
  });
});

test('4. after the hotkey and a blur, toasts close by themselves', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one');
    toast('two');
    await sleep(60);
    document.dispatchEvent(new window.KeyboardEvent('keydown', { altKey: true, code: 'KeyT', bubbles: true }));
    await sleep(30);
    assert.equal(items()[0].dataset.expanded, 'true');
    document.activeElement.blur();                // the user clicks elsewhere
    await sleep(1200);
    assert.deepEqual(shown(), []);
  });
});

test('5a. after a press on a toast that is leaving, later toasts close by themselves', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    toast.dismiss('x');
    assert.ok(await until(() => items().some((e) => e.dataset.removed === 'true')), 'the toast leaves');
    items()[0].dispatchEvent(new window.MouseEvent('pointerdown', { bubbles: true, button: 0 }));
    await until(() => items().length === 0);      // the toast is removed, and the <ol> with it
    document.dispatchEvent(new window.MouseEvent('pointerup', { bubbles: true }));   // nothing to hear it
    toast('two');
    await sleep(1200);
    assert.deepEqual(shown(), []);
  });
});

test('5b. after a press that ends because the toast was dismissed, later toasts close by themselves', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    items()[0].dispatchEvent(new window.MouseEvent('pointerdown', { bubbles: true, button: 0 }));
    toast.dismiss('x');                           // the toast goes while the pointer is down
    await until(() => items().length === 0);
    document.dispatchEvent(new window.MouseEvent('pointerup', { bubbles: true }));
    toast('two');
    await sleep(1200);
    assert.deepEqual(shown(), []);
  });
});

test('6. a toast that leaves keeps no place in the stack when it is updated', async () => {
  await withToaster({}, async () => {
    toast('a', { id: 'a', duration: Infinity });
    toast('b', { id: 'b', duration: Infinity, closeButton: true });
    await sleep(60);
    const offsetOfA = () => items().find((e) => e.textContent === 'a').style.getPropertyValue('--offset');
    assert.equal(offsetOfA(), '14px');            // 'b' is in front of it
    document.querySelector('[data-sonner-toast][data-removed="false"] [data-close-button]').click();
    await sleep(40);
    assert.equal(offsetOfA(), '0px');             // 'b' is leaving: 'a' closes the gap
    toast('b2', { id: 'b', duration: Infinity }); // an update of the leaving toast
    await sleep(60);
    assert.equal(offsetOfA(), '0px');
  });
});

// ---- controls: what the model says holds ----------------------------------

test('control: a toast with a duration closes by itself', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one');
    await sleep(60);
    assert.deepEqual(shown(), ['one']);
    assert.ok(await until(() => items().length === 0, 1500));
  });
});

test('control: toast.dismiss(id) removes the toast and a later toast(id) is shown', async () => {
  await withToaster({}, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    toast.dismiss('x');
    assert.ok(await until(() => items().length === 0, 1500));
    toast('two', { id: 'x', duration: Infinity });
    await sleep(600);
    assert.deepEqual(shown(), ['two']);
  });
});

test('control: toast(id) on a toast that is not leaving updates it', async () => {
  await withToaster({}, async () => {
    toast('one', { id: 'x', duration: Infinity });
    await sleep(60);
    toast('two', { id: 'x', duration: Infinity });
    await sleep(600);
    assert.deepEqual(shown(), ['two']);
  });
});

test('control: while the pointer is over the toasts they stay, and after it leaves they close', async () => {
  await withToaster({ duration: 300 }, async () => {
    toast('one');
    toast('two');
    await sleep(60);
    const ol = document.querySelector('[data-sonner-toaster]');
    ol.dispatchEvent(new window.MouseEvent('mouseover', { bubbles: true }));
    ol.dispatchEvent(new window.MouseEvent('mousemove', { bubbles: true }));
    await sleep(900);
    assert.equal(shown().length, 2);
    ol.dispatchEvent(new window.MouseEvent('mouseout', { bubbles: true }));
    assert.ok(await until(() => items().length === 0, 1500));
  });
});

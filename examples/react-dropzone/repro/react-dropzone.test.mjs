// Replays the counterexamples of ../Dropzone*.tla on the published
// react-dropzone 20.2.3, with real React and jsdom.
//   REACT=18 node --test --test-force-exit react-dropzone.test.mjs
//   REACT=19 node --test --test-force-exit react-dropzone.test.mjs
// Each test asserts what must hold, so a failing test is a bug that reproduced.
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const major = process.env.REACT ?? '19';
const load = createRequire(join(dirname(fileURLToPath(import.meta.url)), `react-${major}`, 'package.json'));
const { JSDOM } = load('jsdom');
const { window } = new JSDOM('<!doctype html><body></body>', { url: 'https://localhost/' });
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
// react-dropzone reads these as globals.
globalThis.DOMException = window.DOMException;
window.isSecureContext = true; // jsdom has none; the File System Access path needs it
const React = load('react');
const { createRoot } = load('react-dom/client');
const { useDropzone } = load('react-dropzone');
const { createElement: h, act, StrictMode } = React;

// A promise the test settles by hand.
const deferred = () => {
  let resolve, reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
};

// A drag or drop event that carries files, as the browser makes one.
const fileEvent = (type, target) => {
  const e = new window.Event(type, { bubbles: true, cancelable: true });
  Object.defineProperty(e, 'dataTransfer', {
    value: { types: ['Files'], items: [{ kind: 'file', type: 'text/plain' }], files: [] },
  });
  return target.dispatchEvent(e);
};

// <div {...getRootProps()}><input/><span id=child/></div>, state shown in data attributes.
function makeZone(options, shared = {}) {
  function Zone(props) {
    const dz = useDropzone({ ...options, ...props });
    shared.dz = dz;
    return h('div', { ...dz.getRootProps(), id: 'root',
      'data-active': String(dz.isDragActive), 'data-dialog': String(dz.isFileDialogActive),
      'data-processing': String(dz.isProcessing), 'data-accepted': String(dz.acceptedFiles.length) },
      h('input', dz.getInputProps()), h('span', { id: 'child' }));
  }
  return Zone;
}

async function mount(element) {
  const container = document.createElement('div');
  document.body.appendChild(container);
  const root = createRoot(container);
  await act(() => root.render(element));
  const attr = (n) => container.querySelector('#root').getAttribute(`data-${n}`);
  return { container, root, attr, el: (s) => container.querySelector(s) };
}
const wrap = (strict, el) => (strict ? h(StrictMode, null, el) : el);

for (const strict of [true, false]) {
  const label = `(StrictMode ${strict}, React ${major})`;

  // A. dragenter's getFilesFromEvent has no abort: its late answer switches
  //    the drag state back on after the drag has ended.
  for (const end of ['dragleave', 'drop']) {
    test(`a late dragenter answer does not reactivate the zone after ${end} ${label}`, async () => {
      const reads = [];
      const getFilesFromEvent = () => { const d = deferred(); reads.push(d); return d.promise; };
      const enters = [];
      const Zone = makeZone({ getFilesFromEvent, onDragEnter: () => enters.push(1) });
      const { attr, el } = await mount(wrap(strict, h(Zone)));
      await act(async () => { fileEvent('dragenter', el('#root')); });
      assert.equal(reads.length, 1);
      // The drag ends before the files of the dragenter are read.
      await act(async () => { fileEvent(end, el('#root')); });
      assert.equal(attr('active'), 'false');
      // Now the read of the dragenter answers.
      await act(async () => { reads[0].resolve([{ kind: 'file', type: 'text/plain' }]); });
      assert.equal(attr('active'), 'false', 'isDragActive is true with no drag going on');
      assert.equal(enters.length, 0, 'onDragEnter ran after the drag ended');
    });
  }

  // B. A picker that rejects with anything but cancel/security leaves the
  //    dialog flagged open, and an open dialog makes the zone ignore drops.
  test(`the file dialog is closed when showOpenFilePicker rejects ${label}`, async () => {
    window.showOpenFilePicker = () => Promise.reject(new TypeError('bad types'));
    try {
      const errors = [];
      const drops = [];
      const Zone = makeZone({ useFsAccessApi: true, onError: (e) => errors.push(e), onDrop: (a) => drops.push(a),
        getFilesFromEvent: async () => [] });
      const { attr, el } = await mount(wrap(strict, h(Zone)));
      await act(async () => { el('#root').click(); });
      assert.equal(errors.length, 1, 'onError gets the rejection');
      assert.equal(attr('dialog'), 'false', 'isFileDialogActive stays true with no dialog');
      await act(async () => { fileEvent('drop', el('#root')); });
      assert.equal(drops.length, 1, 'a drop was ignored');
    } finally { delete window.showOpenFilePicker; }
  });

  test(`the file dialog is closed when getFilesFromEvent rejects after the picker ${label}`, async () => {
    window.showOpenFilePicker = () => Promise.resolve([{}]);
    try {
      const errors = [];
      const Zone = makeZone({ useFsAccessApi: true, onError: (e) => errors.push(e),
        getFilesFromEvent: async () => { throw new Error('unreadable'); } });
      const { attr, el } = await mount(wrap(strict, h(Zone)));
      await act(async () => { el('#root').click(); });
      assert.equal(errors.length, 1);
      assert.equal(attr('dialog'), 'false', 'isFileDialogActive stays true with no dialog');
    } finally { delete window.showOpenFilePicker; }
  });
}

for (const strict of [true, false]) {
  const label = `(StrictMode ${strict}, React ${major})`;

  // C. openDialog's reducer case starts again from the initial state, so it
  //    clears isProcessing while a drop is still being read, and nothing
  //    aborts that read.
  test(`isProcessing stays true while a drop is being read and the dialog opens ${label}`, async () => {
    const reads = [];
    const getFilesFromEvent = () => { const d = deferred(); reads.push(d); return d.promise; };
    const Zone = makeZone({ getFilesFromEvent });
    const { attr, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { fileEvent('drop', el('#root')); });
    assert.equal(attr('processing'), 'true');
    await act(async () => { el('#root').click(); }); // opens the file dialog
    assert.equal(attr('dialog'), 'true');
    assert.equal(reads.length, 1);
    assert.equal(attr('processing'), 'true', 'isProcessing is false while the drop is still being read');
  });

  // D. A window focus while the dialog is open starts a 300 ms timer that is
  //    never cleared; a second focus starts a second one.
  test(`onFileDialogCancel runs once for one dialog ${label}`, async () => {
    let cancels = 0;
    const Zone = makeZone({ onFileDialogCancel: () => { cancels++; } });
    const { attr, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { el('#root').click(); });
    assert.equal(attr('dialog'), 'true');
    await act(async () => {
      window.dispatchEvent(new window.Event('focus'));
      window.dispatchEvent(new window.Event('focus'));
      await new Promise((r) => setTimeout(r, 450));
    });
    assert.equal(attr('dialog'), 'false');
    assert.equal(cancels, 1, 'onFileDialogCancel ran more than once');
  });
}

for (const strict of [true, false]) {
  const label = `(StrictMode ${strict}, React ${major})`;

  // E. The picker's answer begins a run after the cleanup that aborts runs
  //    has already run, so nothing aborts it.
  test(`onDrop does not run after the zone unmounted while the picker was open ${label}`, async () => {
    const picker = deferred();
    window.showOpenFilePicker = () => picker.promise;
    try {
      const drops = [];
      const Zone = makeZone({ useFsAccessApi: true, onDrop: (a) => drops.push(a),
        getFilesFromEvent: async () => [{ name: 'a.txt', type: 'text/plain', size: 1 }] });
      const { container, root, el } = await mount(wrap(strict, h(Zone)));
      await act(async () => { el('#root').click(); }); // the picker is open
      await act(() => root.unmount());                  // the page moves on
      await act(async () => { picker.resolve([{}]); }); // the user picks a file
      assert.equal(drops.length, 0, 'onDrop ran after the unmount');
    } finally { delete window.showOpenFilePicker; }
  });

  // F. dragenter's read is not aborted by the unmount either.
  test(`onDragEnter does not run after the zone unmounted ${label}`, async () => {
    const reads = [];
    const getFilesFromEvent = () => { const d = deferred(); reads.push(d); return d.promise; };
    const enters = [];
    const Zone = makeZone({ getFilesFromEvent, onDragEnter: () => enters.push(1) });
    const { root, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { fileEvent('dragenter', el('#root')); });
    await act(() => root.unmount());
    await act(async () => { reads[0].resolve([{ kind: 'file', type: 'text/plain' }]); });
    assert.equal(enters.length, 0, 'onDragEnter ran after the unmount');
  });

  // Controls: the same steps without the late answer pass, so the tests above
  // fail for that reason and no other.
  test(`control: a dragenter answered before the drag ends leaves the zone idle ${label}`, async () => {
    const reads = [];
    const getFilesFromEvent = () => { const d = deferred(); reads.push(d); return d.promise; };
    const Zone = makeZone({ getFilesFromEvent });
    const { attr, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { fileEvent('dragenter', el('#root')); });
    await act(async () => { reads[0].resolve([{ kind: 'file', type: 'text/plain' }]); });
    assert.equal(attr('active'), 'true');
    await act(async () => { fileEvent('dragleave', el('#root')); });
    assert.equal(attr('active'), 'false');
  });

  test(`control: a picker that is cancelled closes the dialog ${label}`, async () => {
    window.showOpenFilePicker = () => Promise.reject(new window.DOMException('cancelled', 'AbortError'));
    try {
      let cancels = 0;
      const Zone = makeZone({ useFsAccessApi: true, onFileDialogCancel: () => { cancels++; } });
      const { attr, el } = await mount(wrap(strict, h(Zone)));
      await act(async () => { el('#root').click(); });
      assert.equal(attr('dialog'), 'false');
      assert.equal(cancels, 1);
    } finally { delete window.showOpenFilePicker; }
  });

  test(`control: one focus after the dialog opened gives one onFileDialogCancel ${label}`, async () => {
    let cancels = 0;
    const Zone = makeZone({ onFileDialogCancel: () => { cancels++; } });
    const { attr, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { el('#root').click(); });
    await act(async () => {
      window.dispatchEvent(new window.Event('focus'));
      await new Promise((r) => setTimeout(r, 450));
    });
    assert.equal(attr('dialog'), 'false');
    assert.equal(cancels, 1);
  });

  test(`control: a drop that is read while the dialog stays shut sets isProcessing and then the files ${label}`, async () => {
    const reads = [];
    const getFilesFromEvent = () => { const d = deferred(); reads.push(d); return d.promise; };
    const Zone = makeZone({ getFilesFromEvent });
    const { attr, el } = await mount(wrap(strict, h(Zone)));
    await act(async () => { fileEvent('drop', el('#root')); });
    assert.equal(attr('processing'), 'true');
    await act(async () => { reads[0].resolve([{ name: 'a.txt', type: 'text/plain', size: 1 }]); });
    assert.equal(attr('processing'), 'false');
    assert.equal(attr('accepted'), '1');
  });
}

# react-dropzone 20.2.3

[react-dropzone](https://github.com/react-dropzone/react-dropzone) 20.2.3, commit
`acd72dd82bffeb5b921ec3bdbf8fe763c0538e79` (the `v20.2.3` tag, the npm `latest`).
Model, repro and commands: [examples/react-dropzone](../../examples/react-dropzone/README.md).
Checked with Manyan 0.38.1 (the CI pins 0.38.0) and React.tla 0.2.0, against React 18.3.1 and 19.3.1.

Result: **6 bugs, all reproduced on the published package in real React (8 tests), on React 18 and 19, StrictMode on and off.**

## What was modelled

`src/index.tsx`, the `useDropzone` hook (about 1200 lines with its types), for a zone whose
`getFilesFromEvent` is asynchronous (a custom one, or the answer of `showOpenFilePicker`):

* the reducer's fields `isDragActive`, `isFileDialogActive`, `isProcessing` and the files of the last
  run, with the reducer cases `setDraggedFiles`, `openDialog`, `closeDialog`, `setProcessing`,
  `setFiles` and `reset`;
* the refs `dragTargetsRef` (the elements the drag entered), `processingAbortRef` (the
  `AbortController` of the run in flight), `inputRef`, and the mirror `isFileDialogActiveRef`;
* `onDragEnterCb`, `onDragLeaveCb` (with the target counting and the `dragTargetsRef` filter),
  `onDropCb` (also the `change` of the input), `beginProcessing`, `endProcessing`, the commit of
  `setFiles`, the abort in the cleanup of `useEffect(() => () => processingAbortRef.current?.abort(), [])`;
* `openFileDialog` with the native `<input>` and with `showOpenFilePicker` (`useFsAccessApi`): picked,
  cancelled (`AbortError`), another error, a failing read after the pick;
* the window `focus` listener of the effect with `[isFileDialogActive, ..]` and its 300 ms
  `setTimeout`, with the `isFileDialogActive` that the render of the listener closed over;
* the browser as the world: the drag as a sequence of DOM events (`dragenter`, `dragleave`, `drop`
  with a child under the root, in the order the browser dispatches them), the native dialog, the
  window focus events, the abort signals;
* a parent that mounts and unmounts the zone; React 18 and 19; StrictMode on and off.

Bounds: up to 3 moves of the drag cursor (2 in the dialog runs), 1 click, 2 window focus events, 1
unmount, at most 2 mounts and 4 tasks in flight.

## Invariants

In React terms, checked when React has nothing left to do (`Quiescent`) and no task is in flight, unless stated:

1. `NoPhantomDrag`: with no drag over the zone (the cursor is outside, no DOM event is queued), the
   zone does not say `isDragActive`.
2. `NoPhantomDialog`: with no file dialog open in the browser, the zone does not say
   `isFileDialogActive` (a zone that says so ignores every drag and drop).
3. `IsProcessingIsTrue`: while a run that has not been aborted is still reading files, `isProcessing` is true.
4. `OneCancelPerDialog`: `onFileDialogCancel` runs at most once for each opened dialog (always checked).
5. `DropIsCurrent`: `onDrop` runs only for the newest run, and only while the zone is mounted (always checked).
6. `NoLateCallback`: `onDragEnter` does not run after the zone unmounted (always checked).

Each one fails on the model of the code as it is (below), so each can fail. `DropzoneFixed`
(`Fixed = TRUE`) holds all six with and without `Fs`, on React 18 and 19, StrictMode on and off
(about 590,000 states generated, 144,000 distinct, per run).

## Bugs

Bugs 1, 2 and 4 need a `getFilesFromEvent` that answers after other events: the default one answers within
microtasks, before the browser's next event, so a zone that uses it does not show them (a custom
`getFilesFromEvent` is a documented option for reading directories and other async sources). Bugs 3 and 6
need `useFsAccessApi` with `showOpenFilePicker`. Bug 5 needs only the native dialog.

### 1. A late answer to `dragenter` switches the zone back on after the drag ended (medium)

```js
useDropzone({ getFilesFromEvent: async (e) => readSlowly(e) })
```

Counterexample (`DropzoneDrag.tla`, 9 states): the cursor enters the root; `onDragEnterCb` starts
`getFilesFromEvent(event)` and keeps no way to cancel it (`index.tsx:457`); the cursor leaves, and
`onDragLeaveCb` dispatches `isDragActive: false`; the read of the first `dragenter` answers and
dispatches `setDraggedFiles` with `isDragActive: true` (`:485`) and calls the user's `onDragEnter`.
The same happens when a `drop` comes first (the `reset` of `onDropCb` is overwritten; replayed in real
React below). In the model it also happens when the dialog is opened first (`openDialog` resets, the answer
sets the flag again); that order is not replayed in real React. Nothing clears the flag until the next drag. The user sees the active style, and
`isDragAccept` or `isDragReject`, on a zone nobody is dragging over.

Real React (`repro/react-dropzone.test.mjs`):

```
✖ a late dragenter answer does not reactivate the zone after dragleave (StrictMode true, React 19)
  AssertionError: isDragActive is true with no drag going on   'true' !== 'false'
✖ a late dragenter answer does not reactivate the zone after drop (StrictMode false, React 18)
  AssertionError: isDragActive is true with no drag going on   'true' !== 'false'
✔ control: a dragenter answered before the drag ends leaves the zone idle
```

Severity: **medium** (stuck UI until the next drag; wrong data shown). The window is the time the read takes.
Fix, checked in the model (`Fixed = TRUE`; not run against the real code): a generation counter in a ref,
bumped by `onDragLeaveCb` when the last target leaves, by `onDropCb`, by `openFileDialog` and by the unmount
cleanup, and compared by the answer of `onDragEnterCb` before it dispatches. Upstream: **not reported**
(searched `isDragActive`, `getFilesFromEvent`, `dragenter` in issues and PRs; #1450 and #1415 are about
`isDragReject` after a drop, not about a late read; PR #1523 aborts runs of `onDropCb` on unmount and does not touch `onDragEnterCb`).

### 2. `onDragEnter` runs after the zone unmounted (low)

Same cause as 1: the read of `dragenter` has no abort signal, and the unmount cleanup aborts only
`processingAbortRef`. Counterexample (`DropzoneLate.tla`, 9 states): enter, unmount, the read answers; the
user's `onDragEnter` runs on a gone component.

```
✖ onDragEnter does not run after the zone unmounted (StrictMode true, React 19)
  AssertionError: onDragEnter ran after the unmount
```

Severity: **low** (a callback on a gone UI; the `dispatch` is a no-op). Upstream: **not reported**.
The fix of 1 covers it (the unmount cleanup bumps the counter).

### 3. A picker that rejects, or a read that fails after the pick, leaves the dialog flagged open, and the zone ignores every drag and drop (medium)

```js
useDropzone({ useFsAccessApi: true })     // in a secure context with showOpenFilePicker
```

Counterexample (`DropzoneDialog.tla`, 7 states, `Fs`): the user clicks; `openFileDialog` dispatches
`openDialog` (`isFileDialogActive: true`, `index.tsx:809`) and calls `showOpenFilePicker`; the promise
rejects with an error that is not `AbortError`, `SecurityError` or `NotAllowedError` (the test uses a
`TypeError`); the `catch` reaches `onErrCb(e)` (`:868`) and
nothing dispatches `closeDialog`. The second form: the pick succeeds and `getFilesFromEvent(handles)`
rejects, which is also before the `closeDialog` of the next `then`. From then on `onDragEnterCb`
returns early, and `onDropCb` returns early for any event with a `dataTransfer`
(`isFileDialogActiveRef.current`, `:729`) until the user clicks again.

```
✖ the file dialog is closed when showOpenFilePicker rejects (StrictMode true, React 19)
  AssertionError: isFileDialogActive stays true with no dialog
✖ the file dialog is closed when getFilesFromEvent rejects after the picker (StrictMode false, React 18)
  AssertionError: isFileDialogActive stays true with no dialog
✔ control: a picker that is cancelled closes the dialog
```

(The first test, in its next assertion, also fails with `a drop was ignored`.)

Severity: **medium**: a stuck UI that only a second click undoes, and `isFileDialogActive` is exposed to the
app. Fix (model, `Fixed = TRUE`): dispatch `closeDialog` in the `catch` for every error. Upstream: the
second form is **open PR [react-dropzone/react-dropzone#1612](https://github.com/react-dropzone/react-dropzone/pull/1612)**
("close the file dialog before reading files picked with showOpenFilePicker", it describes it);
the first form (the picker itself rejects with another error) is **not reported**, and #1612 does not
change that path.

### 4. Opening the file dialog clears `isProcessing` while a drop is still being read (low)

Counterexample (`DropzoneRun.tla`, 11 states, native input): a drop starts a run (`isProcessing: true`,
a `getFilesFromEvent` in flight); the user clicks the zone; the reducer case `openDialog` returns
`{...initialState, isFileDialogActive: true}` (`index.tsx:1078`), which sets `isProcessing: false` and empties
the files, and `openFileDialog` does not abort the run. The read then answers, commits its files and fires `onDrop`
while the dialog is open. In between, a spinner driven by `isProcessing` is off for work that goes on, and the
docs say the flag spans "the whole pipeline".

```
✖ isProcessing stays true while a drop is being read and the dialog opens (StrictMode true, React 19)
  AssertionError: isProcessing is false while the drop is still being read
```

Severity: **low** (a narrow window, and the drop is still delivered). Fix (model): abort the run in
`openFileDialog` as `clearFiles` does, so the state and the run agree. Upstream: **not reported**.

### 5. Two window focus events give two `onFileDialogCancel` calls for one dialog (low)

Counterexample (`DropzoneCancel.tla`, 10 states, native input): the user opens the dialog and cancels it, so the
window gets focus: `onWindowFocus` (which closed over `isFileDialogActive: true`) starts a 300 ms timer
(`index.tsx:365-368`); another focus event within 300 ms (the window losing and regaining focus) starts a second timer, because the
state is still active; both timers see no files, and both dispatch `closeDialog` and call `onFileDialogCancel`.
Nothing clears the timer (the listener's cleanup only removes the listener).

```
✖ onFileDialogCancel runs once for one dialog (StrictMode true, React 18)
  AssertionError: onFileDialogCancel ran more than once
✔ control: one focus after the dialog opened gives one onFileDialogCancel
```

Severity: **low** (a callback twice, narrow window). Fix (model): clear the timer in flight before setting
another, and ignore a focus after the timer has fired and before the render. The fix of the first part alone is
not enough in the model: a focus between the first timer and its render starts a new one. Upstream: **not reported**
(#575 and #1031 are about the callback not firing).

### 6. The picker's answer after an unmount runs `onDrop` on a gone component (low)

Counterexample (`DropzoneUnmount.tla`, 11 states, `Fs`): the user clicks and the OS picker opens; the page
unmounts the zone (a route change on a timer or a socket message: the page runs while the picker is open);
the cleanup aborts `processingAbortRef.current`, which is still null; the user picks a file, and
`.then(handles => { signal = beginProcessing(); ... })` (`index.tsx:829`) starts a new run **after** the
cleanup, so nothing aborts it; `setFiles` commits and calls `onDrop`, `onDropAccepted`.

```
✖ onDrop does not run after the zone unmounted while the picker was open (StrictMode true, React 19)
  AssertionError: onDrop ran after the unmount
```

Severity: **low** (a narrow trigger; the callback is the one PR #1523 meant to stop for the drop path). Fix (model):
a ref that the mount effect sets and its cleanup clears, checked before `beginProcessing()`. Upstream: **not
reported**; PR #1523 (merged 2026-10-10) added the abort on unmount for the `onDropCb` run and not for this path.

## Model mistakes fixed on the way

* The first model offered a handler only when the world had an event for it, as a function of the world in
  `Render`. `Render` runs again only after a state change, so no event was ever offered and the search
  ended in 13 states. The handlers are now always on screen and check the world themselves
  ([#91](https://github.com/soasme/React.tla/issues/91)).
* The first `DropzoneCancel` fired a window focus while the native dialog was open, which a browser does not do
  (focus returns when the dialog closes). A focus now closes the dialog; another one cannot come while it is open.
* The first `NoPhantomDialog` was violated by a native dialog that the user closed with a file, between the
  `change` event and its delivery. It now waits for the queue of DOM events to be empty.
* The first fix of bug 5 (cleanup of the focus effect cancels the timers) failed in the model for a focus
  between a timer and the render; that is not a model mistake (it is the real window of the bug), so the fix
  keeps a ref.

No violation was dismissed as a model mistake after a failed repro: every counterexample of the final
model was replayed in real React.

## Not modelled

* `accept`, size, `validator` and `getErrorMessage` (every file is accepted, no validator, so `setFiles`
  commits at once); the async-validator branch of `setFiles` and its `signal.aborted` checks.
* `noDrag`, `disabled`, `noDragEventsBubbling`, `noClick`, `noKeyboard`, paste, focus and keyboard state, `autoFocus`.
* `isDragGlobal` (the module-level `useSyncExternalStore` drag tracker), the document `drop` and `dragover`
  listeners, `clearFiles`, `removeFile`, two zones on one page.
* The `SecurityError`/`NotAllowedError` fallback to the native input.
* The default `getFilesFromEvent` (it answers in microtasks, before the next browser event).
* Time: the 300 ms timer is a task that can end after any other step ([#75](https://github.com/soasme/React.tla/issues/75)),
  so the model also allows a timer that ends after the user acted again, as a slow timer can.
* Real browsers: the repro uses jsdom, plain `Event`s that carry a `dataTransfer`, and promises that the test settles;
  the timing of real `dragenter` answers, focus events and pickers is not reproduced.
* The fixes were checked in the model, and not against the real code.

React.tla gaps met: events that depend on the world must be always on screen ([#91](https://github.com/soasme/React.tla/issues/91));
an ordered pair of DOM events needs a queue in the world ([#92](https://github.com/soasme/React.tla/issues/92));
the window `focus` listener is an event of the component ([#40](https://github.com/soasme/React.tla/issues/40));
`isFileDialogActiveRef.current = isFileDialogActive` is written during render ([#46](https://github.com/soasme/React.tla/issues/46));
timers have no delay ([#75](https://github.com/soasme/React.tla/issues/75)); events between a task and the render it causes ([#87](https://github.com/soasme/React.tla/issues/87)).

## Rerun

```sh
cd examples/react-dropzone
./check.sh                         # the models: 12 for each bug, 0 for DropzoneFixed
cd repro && npm run install:all && npm run test:18 && npm run test:19
```

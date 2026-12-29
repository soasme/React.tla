# react-dropzone 20.2.3 under React.tla

Models `useDropzone` of [react-dropzone](https://github.com/react-dropzone/react-dropzone)
20.2.3 (`acd72dd82bffeb5b921ec3bdbf8fe763c0538e79`, the `v20.2.3` tag; the npm `latest` and the
code the repro tests install). The write-up is in
[docs/bugs-found/react-dropzone.md](../../docs/bugs-found/react-dropzone.md).

| file | what it is |
|---|---|
| `Dropzone.tla` | the model: the hook's reducer and refs, the drag handlers, `onDropCb`, `openFileDialog` (native input and `showOpenFilePicker`), the window focus listener and its timer, the processing runs and their abort signals; the browser as the world; the invariants; `Fixed = TRUE` applies the fix of each bug |
| `DropzoneDrag`, `DropzoneLate`, `DropzoneDialog`, `DropzoneRun`, `DropzoneCancel`, `DropzoneUnmount` (`.tla`, `.cfg`) | one invariant of `Dropzone.tla` each; every one is violated |
| `DropzoneFixed.tla`, `.cfg` | all six invariants with `Fixed = TRUE`; holds |
| `check.sh` | the models on React 18 and 19, StrictMode on and off, with `Fs` (the File System Access API) on and off for the fixed model |
| `repro/` | the counterexamples on the published package in real React 18.3.1 and 19.3.1 |

## Rerun the models

Needs [Manyan](https://github.com/soasme/manyan/releases) 0.38.x.

```sh
cd examples/react-dropzone
./check.sh          # exit 12 is a violated invariant; FAST=1 skips the (slower) fixed runs
manyan -DTLA-Library=../../modules -noGenerateSpecTE DropzoneDrag.tla    # prints the counterexample
```

`check.sh` writes nothing into the repository. The seven specs are also listed in the
repository's `tlasm.json`, so `node tests/models.mjs` runs them (six are expected to fail with a
safety failure, `DropzoneFixed` to pass).

## Rerun the repro in real React

```sh
cd examples/react-dropzone/repro
npm run install:all     # npm ci in react-18 and react-19
npm run test:18
npm run test:19
```

Each test asserts what must hold, so a failing test is a bug that reproduced. The four tests named
`control:` pass: they take the same steps without the late answer, the second focus or the second
unmount. The tests use `jsdom` with React's `act`; `getFilesFromEvent` and `showOpenFilePicker`
are promises that the test settles by hand. Drag events are plain `Event`s with a
`dataTransfer` that lists `Files`, as jsdom has no `DragEvent`.

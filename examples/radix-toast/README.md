# @radix-ui/react-toast 1.3.8 under React.tla

Model and real-React repros for the `Toast.Provider`, `Toast.Viewport` and `Toast.Root` of
[Radix Primitives](https://github.com/radix-ui/primitives) `@radix-ui/react-toast` 1.3.8
(`packages/react/toast/src/toast.tsx` at the release commit
`ae67d893d5baa65cd3fd155447dce618f0ab3802`, the npm package 1.3.8). No code of the project is copied here.
The write-up is [docs/bugs-found/radix-toast.md](../../docs/bugs-found/radix-toast.md).

| file | what it is |
|---|---|
| `RadixToast.tla/.cfg` | The close timer of `ToastImpl` with its pause and resume, the Viewport's native listeners and the Provider's `isClosePausedRef`, `toastCount`, the Viewport node, `useControllableState`, `onEscapeKeyDown`, a clock and a user (pointer, focus, window). Six invariants. As committed (`Fix = {}`) it is violated; `Fix` is the set of changes the write-up describes. |
| `run.sh` | Runs each invariant on each setting, on React 18 and 19, StrictMode on and off, as the library is and with the change that fixes it: 160 runs, and checks every exit code. |
| `repro.test.mjs` | The bugs in real React with `@radix-ui/react-toast` 1.3.8 from npm, in jsdom, with Node's mock timers. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 22+, Java for Manyan, Manyan 0.38.0 (`pip install manyan==0.38.0`), and network access.

```sh
cd examples/radix-toast
manyan -add https://github.com/soasme/React.tla   # once; writes tlasm_modules/
./run.sh                                           # the model checks, about 40 minutes
manyan -noGenerateSpecTE RadixToast.tla            # one counterexample, exit status 12
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`npm test` fails 20 of 34 tests on React 18.3.1 and on 19.3.1 (10 with StrictMode off, 10 on); the 14 controls pass.
To run one invariant on one setting by hand, copy
`RadixToast.cfg`, set the constants (`Hover`, `Focus`, `Blur`, `Remount`, `Hide`, `DurChange`, `Esc`, `Controlled`,
`ForceMount`, `LateViewport`, `MaxEvents`, `Fix`) and keep one `INVARIANT` line.

From the repository root, `node tests/models.mjs` checks `RadixToast.tla` with the other models of `tlasm.json`.

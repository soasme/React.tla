# Floating UI under React.tla

Model and real-React repros for `useHover` (with `safePolygon`), `useFocus` and `useDismiss`
on the root context, and for `useFloating` with `autoUpdate`, of
[Floating UI](https://github.com/floating-ui/floating-ui) `@floating-ui/react` 0.27.20 (tag
`@floating-ui/react@0.27.20`, commit `12d94738472e922e1b3fa31b02b2b61b9ed77e6a`; it uses
`@floating-ui/react-dom` 2.1.10 and `@floating-ui/dom` 1.8.1). No code of the project is copied
here. The write-up is [docs/bugs-found/floating-ui.md](../../docs/bugs-found/floating-ui.md).

| file | what it is |
|---|---|
| `Hover.tla/.cfg` | `useHover`, `useFocus`, `useDismiss`, the `openchange` emitter and `safePolygon`'s timer, with the listeners they add to the DOM, their timers and refs in the world, and the user (pointer, focus, Escape, the app) as steps of `Env`. Six invariants. As committed (`Fixed = FALSE`) it is violated. |
| `HoverFixed.tla/.cfg` | The same with `Fixed = TRUE`, the changes the write-up describes: five of the invariants hold. |
| `Position.tla/.cfg` | `useFloating` of `@floating-ui/react-dom` with `whileElementsMounted: autoUpdate`: `update()`, the result of `computePosition`, `isPositioned`, the subscription, the reference and the floating element replaced. `Async = TRUE` is a custom `platform` that measures asynchronously. Three invariants. |
| `PositionFixed.tla/.cfg` | The same with `Fixed = TRUE`. |
| `run.sh` | Runs each invariant on four setups of `Hover.tla` and on `Position.tla`, on React 18 and 19, StrictMode on and off, as the library is and with the changes, and checks every exit code. |
| `repro.test.mjs`, `setup.mjs` | The bugs in real React with the library from npm, in jsdom, with `node:test` fake timers. The bug tests fail on purpose; the controls pass. |

## Run

Needs Node 20+, Java for Manyan, Manyan 0.38.x (`pip install manyan`), and network access.

```sh
cd examples/floating-ui
manyan -add https://github.com/soasme/React.tla    # once; writes tlasm_modules/
./run.sh                                            # the model checks, about 15 minutes
manyan -noGenerateSpecTE Hover.tla                  # one counterexample, exit status 12
manyan -noGenerateSpecTE HoverFixed.tla             # no error
npm install
for v in 18 19; do npm run react:$v && npm test; done
```

`npm test` fails 16 of 34 tests on React 18.3.1 and on 19.3.1: the 8 bug scenarios of the 6 bugs,
each with StrictMode off and on. The other 18 pass: the controls, and the `FloatingPortal` check.
To run one invariant on one setup by hand, copy `Hover.cfg`, set `OD`, `CD`, `Safe`, `Focus`,
`Fixed`, and keep one `INVARIANT` line.

The setups of `Hover.tla` are given by four booleans: `OD` (`delay.open` greater than 0), `CD`
(`delay.close`), `Safe` (`handleClose: safePolygon()`) and `Focus` (`useFocus`). `MaxEvents`
bounds the user's steps (pointer moves, focus, Escape, the app closing the popover, the reference
replaced, the component hidden and shown).

From the repository root, `node tests/models.mjs` checks `Hover.tla`, `HoverFixed.tla`,
`Position.tla` and `PositionFixed.tla` with the other models of `tlasm.json`.

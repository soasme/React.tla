# Roadmap

React.tla aims to let you check a React component against what React does,
before users find the orders that break it. Three goals, in order:

1. **Coverage.** Model the hooks and features that real components use, each
   with a conformance test against real React. A feature that real React cannot
   confirm is not modelled.
2. **Bugs in real projects.** Model popular libraries and reproduce every
   violation in real React. [docs/bugs-found](docs/bugs-found/index.md) lists
   them. A gap a model runs into becomes an issue here.
3. **Skill quality.** An agent with the [react-tla skill](skills/react-tla)
   should write a model that checks and that reports no false bug.

A later goal never costs an earlier one. [GOALS.md](GOALS.md) measures each.

## Releases

Each release is a [milestone](https://github.com/soasme/React.tla/milestones),
and each item is an issue with a pull request.

### 0.3.0: hooks and features still missing

* `<Activity>` ([#32](https://github.com/soasme/React.tla/issues/32)). `forwardRef`, `useImperativeHandle`, `useId`, portals and form actions are done.
* What modelling react-hot-toast showed: `InitState` reading the world ([#37](https://github.com/soasme/React.tla/issues/37)), timers and a clock ([#38](https://github.com/soasme/React.tla/issues/38)), identity of stored objects ([#39](https://github.com/soasme/React.tla/issues/39)).
* A render when `useActionState` dispatches while busy ([#124](https://github.com/soasme/React.tla/issues/124)).
* The skill's list of what is not modelled ([#36](https://github.com/soasme/React.tla/issues/36)).

### 0.4.0: events, effects and refs from outside React

* A TLC error on a queued boolean update ([#42](https://github.com/soasme/React.tla/issues/42)).
* Events from the world to listeners ([#40](https://github.com/soasme/React.tla/issues/40)), object refs on host elements ([#41](https://github.com/soasme/React.tla/issues/41)), tasks before the first render ([#43](https://github.com/soasme/React.tla/issues/43)), render-phase writes ([#46](https://github.com/soasme/React.tla/issues/46)), `Env` results that start tasks and write refs ([#47](https://github.com/soasme/React.tla/issues/47)).
* `useEffectEvent` ([#57](https://github.com/soasme/React.tla/issues/57)), `useInsertionEffect` ([#58](https://github.com/soasme/React.tla/issues/58)), `flushSync` ([#59](https://github.com/soasme/React.tla/issues/59)).
* What the later scans showed: TLC and class state ([#68](https://github.com/soasme/React.tla/issues/68)), errors from handlers and writes ([#71](https://github.com/soasme/React.tla/issues/71)), updaters that call into the world ([#74](https://github.com/soasme/React.tla/issues/74)), timer order ([#75](https://github.com/soasme/React.tla/issues/75)), setters passed as props ([#76](https://github.com/soasme/React.tla/issues/76)).
* Ref callbacks, effects and tasks closer to React: [#79](https://github.com/soasme/React.tla/issues/79), [#80](https://github.com/soasme/React.tla/issues/80), [#82](https://github.com/soasme/React.tla/issues/82), [#83](https://github.com/soasme/React.tla/issues/83), [#84](https://github.com/soasme/React.tla/issues/84), [#85](https://github.com/soasme/React.tla/issues/85), [#94](https://github.com/soasme/React.tla/issues/94), [#96](https://github.com/soasme/React.tla/issues/96), [#97](https://github.com/soasme/React.tla/issues/97), [#102](https://github.com/soasme/React.tla/issues/102), [#103](https://github.com/soasme/React.tla/issues/103), [#110](https://github.com/soasme/React.tla/issues/110), [#111](https://github.com/soasme/React.tla/issues/111), [#119](https://github.com/soasme/React.tla/issues/119), [#125](https://github.com/soasme/React.tla/issues/125), [#128](https://github.com/soasme/React.tla/issues/128), [#129](https://github.com/soasme/React.tla/issues/129), [#130](https://github.com/soasme/React.tla/issues/130).
* Every example's models run in CI ([#60](https://github.com/soasme/React.tla/issues/60)).

### 0.5.0: async data, Suspense and the server

* A task that ends in a result or an error ([#49](https://github.com/soasme/React.tla/issues/49)), and one that several callers await ([#50](https://github.com/soasme/React.tla/issues/50)).
* A reducer that reads the world ([#52](https://github.com/soasme/React.tla/issues/52)), and `Suspend` naming its promise ([#53](https://github.com/soasme/React.tla/issues/53)).
* Suspense in a server render and streaming ([#61](https://github.com/soasme/React.tla/issues/61)).
* Whether server components can be modelled ([#62](https://github.com/soasme/React.tla/issues/62)).
* More of class components and the DOM: [#66](https://github.com/soasme/React.tla/issues/66), [#67](https://github.com/soasme/React.tla/issues/67), [#69](https://github.com/soasme/React.tla/issues/69).
* Stores, refs, props and events: [#70](https://github.com/soasme/React.tla/issues/70), [#81](https://github.com/soasme/React.tla/issues/81), [#86](https://github.com/soasme/React.tla/issues/86), [#87](https://github.com/soasme/React.tla/issues/87), [#91](https://github.com/soasme/React.tla/issues/91), [#92](https://github.com/soasme/React.tla/issues/92), [#98](https://github.com/soasme/React.tla/issues/98), [#101](https://github.com/soasme/React.tla/issues/101), [#107](https://github.com/soasme/React.tla/issues/107), [#108](https://github.com/soasme/React.tla/issues/108), [#113](https://github.com/soasme/React.tla/issues/113), [#114](https://github.com/soasme/React.tla/issues/114), [#115](https://github.com/soasme/React.tla/issues/115), [#116](https://github.com/soasme/React.tla/issues/116), [#117](https://github.com/soasme/React.tla/issues/117), [#118](https://github.com/soasme/React.tla/issues/118), [#120](https://github.com/soasme/React.tla/issues/120), [#126](https://github.com/soasme/React.tla/issues/126), [#127](https://github.com/soasme/React.tla/issues/127), [#131](https://github.com/soasme/React.tla/issues/131).
* A measure of what the skill produces ([#63](https://github.com/soasme/React.tla/issues/63)).

## Not planned

* `useDebugValue` and `<Profiler>`. They change no behaviour a property could name.
* React before 18. The tests pin React 18.3.1 and 19.3.1.
* Experimental APIs, until a stable release has them.
* Styles, layout, DOM measurement and animation.
* React Native and other renderers.
* Real time. Timers are ordered, not measured.

## Projects to scan

Popular, permissively licensed libraries whose behaviour depends on timing or
effects. Stars as of 2026-12-30.

Done: usehooks-ts, zustand, react-hot-toast, use-debounce, swr, jotai,
react-hook-form, react-transition-group, valtio, sonner, downshift, ahooks,
react-intersection-observer, react-dropzone, vaul, TanStack Virtual, cmdk,
formik, react-infinite-scroll-component, TanStack Query, notistack, react-redux,
react-idle-timer, Radix Toast, Motion AnimatePresence, Floating UI, Radix
Presence and dnd-kit ([docs/bugs-found](docs/bugs-found/index.md)).

No new scans are being started. The queue below is kept, in order, for later
ones.

| project | stars | what to check |
|---|---|---|
| [react-textarea-autosize](https://github.com/Andarist/react-textarea-autosize) | 2,400 | resize in layout effects and window listeners |
| [react-countdown](https://github.com/ndresx/react-countdown) | 800 | intervals, pause and restart through a ref |
| [Embla Carousel](https://github.com/davidjerleke/embla-carousel) | 8,700 | autoplay timers and re-initialisation |
| [Headless UI](https://github.com/tailwindlabs/headlessui) `Transition` | 28,900 | nested transitions and interrupted ones |
| [react-toastify](https://github.com/fkhadra/react-toastify) | 13,400 | queue, pause on blur and dismiss |
| [react-resizable-panels](https://github.com/bvaughn/react-resizable-panels) | 5,500 | layout effects, registration of panels and persistence |
| [react-select](https://github.com/JedWatson/react-select) `Async` | 28,000 | stale option loads and input state |
| [react-hotkeys-hook](https://github.com/JohannesKlauss/react-hotkeys-hook) | 3,500 | listener cleanup and stale callbacks |
| [react-use](https://github.com/streamich/react-use) async and timer hooks | 44,000 | unmounts, stale results and intervals |
| [react-spring](https://github.com/pmndrs/react-spring) `useTransition` | 29,400 | exits that are interrupted |
| [react-focus-lock](https://github.com/theKashey/react-focus-lock) | 1,400 | deferred focus and nested locks |
| [react-modal](https://github.com/reactjs/react-modal) | 7,400 | close timers and body classes with several modals |
| [react-player](https://github.com/cookpete/react-player) | 10,300 | ready state and calls before the player loads |

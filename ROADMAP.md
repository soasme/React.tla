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

* `useId` ([#29](https://github.com/soasme/React.tla/issues/29)), portals ([#30](https://github.com/soasme/React.tla/issues/30)), `useFormStatus` and form actions ([#31](https://github.com/soasme/React.tla/issues/31)), `<Activity>` ([#32](https://github.com/soasme/React.tla/issues/32)). `forwardRef` and `useImperativeHandle` are done.
* What modelling react-hot-toast showed: `InitState` reading the world ([#37](https://github.com/soasme/React.tla/issues/37)), timers and a clock ([#38](https://github.com/soasme/React.tla/issues/38)), identity of stored objects ([#39](https://github.com/soasme/React.tla/issues/39)).
* The skill's list of what is not modelled ([#36](https://github.com/soasme/React.tla/issues/36)).

### 0.4.0: events, effects and refs from outside React

* A TLC error on a queued boolean update ([#42](https://github.com/soasme/React.tla/issues/42)).
* Events from the world to listeners ([#40](https://github.com/soasme/React.tla/issues/40)), object refs on host elements ([#41](https://github.com/soasme/React.tla/issues/41)), tasks before the first render ([#43](https://github.com/soasme/React.tla/issues/43)), render-phase writes ([#46](https://github.com/soasme/React.tla/issues/46)), `Env` results that start tasks and write refs ([#47](https://github.com/soasme/React.tla/issues/47)).
* `useEffectEvent` ([#57](https://github.com/soasme/React.tla/issues/57)), `useInsertionEffect` ([#58](https://github.com/soasme/React.tla/issues/58)), `flushSync` ([#59](https://github.com/soasme/React.tla/issues/59)).
* Every example's models run in CI ([#60](https://github.com/soasme/React.tla/issues/60)).

### 0.5.0: async data, Suspense and the server

* A task that ends in a result or an error ([#49](https://github.com/soasme/React.tla/issues/49)), and one that several callers await ([#50](https://github.com/soasme/React.tla/issues/50)).
* A reducer that reads the world ([#52](https://github.com/soasme/React.tla/issues/52)), and `Suspend` naming its promise ([#53](https://github.com/soasme/React.tla/issues/53)).
* Suspense in a server render and streaming ([#61](https://github.com/soasme/React.tla/issues/61)).
* Whether server components can be modelled ([#62](https://github.com/soasme/React.tla/issues/62)).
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

Done: usehooks-ts, zustand, react-hot-toast, use-debounce, swr, jotai and
react-hook-form ([docs/bugs-found](docs/bugs-found/index.md)).

In progress: sonner, react-transition-group, valtio and
react-intersection-observer.

Queue, in order:

| project | stars | what to check |
|---|---|---|
| [ahooks](https://github.com/alibaba/hooks) `useRequest` | 15,000 | polling, retry, cancellation and stale responses |
| [downshift](https://github.com/downshift-js/downshift) | 12,300 | reducer state, controlled props and focus events |
| [react-dropzone](https://github.com/react-dropzone/react-dropzone) | 11,200 | async file reads and drag counters |
| [vaul](https://github.com/emilkowalski/vaul) | 8,900 | open and close timers, controlled state |
| [cmdk](https://github.com/dip/cmdk) | 13,600 | item registration in effects and filtering |
| [TanStack Virtual](https://github.com/TanStack/virtual) | 7,300 | measurement through refs and external updates |
| [formik](https://github.com/jaredpalmer/formik) | 34,300 | async validation and submit races |
| [react-infinite-scroll-component](https://github.com/ankeetmaini/react-infinite-scroll-component) | 3,100 | load triggers and repeated requests |
| [react-idle-timer](https://github.com/SupremeTechnopriest/react-idle-timer) | 1,200 | timers, pause and cross-tab messages |
| [notistack](https://github.com/iamhosseindhv/notistack) | 4,100 | queue, limits and auto-dismiss (check its license first) |
| [react-textarea-autosize](https://github.com/Andarist/react-textarea-autosize) | 2,400 | resize in layout effects and window listeners |
| [react-countdown](https://github.com/ndresx/react-countdown) | 800 | intervals, pause and restart through a ref |

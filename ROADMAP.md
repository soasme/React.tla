# Roadmap

React.tla should become a **composable formal runtime for React applications**.
Model a component once, compose it with other components and with the world
outside React, state what the application promises, and check every behaviour
within a declared model. When a promise is broken, take the counterexample
back to the real application as a runnable regression test.

Correctness comes before coverage, coverage before automation, and automation
before scale. A fast check of the wrong model is not evidence of correctness.

## Where we are

Reviewed against main at [`ff223df`](https://github.com/soasme/React.tla/tree/ff223dfc239dacc6ad3c30256c2795274c00a4fb)
(2026-12-30). The latest release at this point is v0.3.0; the notes below
describe main, which already includes additional changes.

| Area | What exists | Gap |
|---|---|---|
| Runtime | [React](modules/React.tla) already owns a single tree, render/commit scheduling, queues, refs, tasks, effects and world state. [ReactRender](modules/ReactRender.tla), [ReactCommit](modules/ReactCommit.tla), [ReactQueue](modules/ReactQueue.tla) and [ReactElements](modules/ReactElements.tla) provide the implementation and API. | Make the existing runtime the explicit composition boundary. Component behaviour is still supplied as application-wide operators; environment, identity and scheduling gaps prevent faithful composition in some cases. |
| Real applications | [28 library case studies](docs/bugs-found/index.md) and 101 example configurations registered in [tlasm.json](tlasm.json). [tests/models.mjs](tests/models.mjs) checks expected outcomes and rejects unregistered example configurations. | Many case studies have bespoke drivers and partial models; a model verdict alone does not run the real application regression. |
| Conformance and versions | [75 JSON scenarios](tests/conformance/scenarios), a shared [TLA+ driver](tests/conformance/Scenario.tla) and [real React driver](tests/conformance/react.mjs). [run.mjs](tests/conformance/run.mjs) compares observed and allowed log sets for React 18.3.1 and 19.3.1, in plain, strict and production modes. CI checks both supported model checkers and swaps versions on batching and Suspense scenarios. | Evidence is mainly console output. The scenario DSL and log normalisation cover selected behaviours, not all of React. Version differences need first-class, queryable results. |
| Counterexamples | `Trace`, `log`, the skill's `ALIAS Brief`, source comments and hand-written real-React repros already help explain failures. | No common, machine-readable action trace or general counterexample-to-JSX replay runner. |
| Extraction | The [react-tla skill](skills/react-tla) translates source manually or with an agent, states invariants and bounds, and asks for a real reproduction. | No deterministic TypeScript/JSX extraction pipeline or checked source mapping. |
| End-to-end | `InitialWorld`, `Env`, `Do` and `Task` can represent stores and servers, as in [SWR](examples/swr/Swr.tla) and [TanStack Query](examples/tanstack-query/TanstackQuery.tla). | No reusable contract for composing an actual frontend and backend protocol or checking multiple clients together. |
| Scale and foundations | `Trace = FALSE`, `Bounded`, and portable finite-model tests are already available. | No shared performance baseline, reduction-preservation tests, or machine-checked proof of the runtime's semantic rules. |

The [test workflow on the reviewed commit](https://github.com/soasme/React.tla/actions/runs/52698915698)
passed. That is evidence about the existing scenarios and configured models,
not a proof of the full React implementation. [GOALS.md](GOALS.md) records
earlier measurements; refresh those as new milestone evidence becomes available.

## P0: One trustworthy runtime and evidence loop

**Release gate:** applications can compose independently described components
under one runtime, and a reported violation can be traced to reproducible
evidence. Close known semantic gaps for that supported subset before adding
more library scans. P0 is the first deliverable, not a claim that every React
feature has to be complete.

### P0.1 Unified semantics and component-tree composition

Keep one `Spec` with a shared scheduler, not a separate state machine per
hook or library. Make contracts for component type, initial hook state,
render output, events, effects, reducer/updater calls and task completions
explicit. Provide a way to assemble independently authored modules into the
existing `Render`, `InitState`, `Do` and `Apply` operators (for example,
generated, namespaced dispatch tables; do not assume TLA+ operators are
ordinary first-class values). Components should be reusable without copying
their internals or introducing a second scheduler.

Use the existing path-and-generation identity, and define what happens to
state, queued updates, closures, subscriptions, refs and tasks when a keyed
child moves, hides, unmounts or is replaced. Define ownership of local state
and shared world resources, how props, callbacks and context cross a component
boundary, and how external events are ordered relative to React work.

* Prioritise the known failures in effect/handler scheduling, explicit store
  notification, ref/host identity, parent setters, class closures and
  render-phase writes. Preserve the distinction between render, commit and
  passive work; do not invent intermediate states simply to expose them.
* Write executable runtime invariants now (tree/instance identity, queue
  ownership, cleanup order and no committed state update to a dead generation).
  Mark unsupported effects, operations and configurations explicitly.

**Done when:**

- Two independently defined component modules can be installed and composed
  without modifying the runtime, with two instances of one component under
  different keys and props. One fixture combines a parent, keyed children,
  context, a shared store and an async task.
- The fixture exercises reorder/remount, callback-to-parent, store notification,
  a pending transition and cleanup; its positive and negative controls match
  real React in all applicable pinned version/mode cells.
- All existing conformance cases, example configurations and refusal tests
  still pass. Every newly supported semantic rule has a real-React scenario
  and a negative or mutation test that would detect a broken rule.

### P0.2 Real-world bug discovery, regressions and evidence

Reuse the existing examples before expanding the scan queue. A finding must
be assigned a stable ID and classified as a real application/library failure,
known upstream issue, model gap, unconfirmed, or fixed/negative control.
Discovery by model checking and discovery by reading or fuzzing are separate.
A real React failure is not necessarily a newly reported upstream bug.

Create a versioned evidence record alongside the existing case-study pages:
source revision and lockfile, React and runtime/checker versions, mode,
model/config, assumptions and bounds, property, verdict (including incomplete
or unsupported), trace, repro command and observed result, upstream status
with date, and a fixed/control result when applicable. Publish a generated,
searchable index that can be filtered by React version, library, hook/feature,
property, failure classification and reproduction status.

**Done when:**

- All 28 existing case-study pages have indexed records, with links to their
  model and real-React evidence; missing evidence is labelled rather than
  filled in. All 101 existing example configs remain covered by the model
  gate. The counts are snapshot baselines, not ceilings.
- CI has a separate reproducibility gate for real-React controls and repros,
  with exact dependencies. A deliberately failing bug repro is validated
  against the expected assertion, not any non-zero exit. Start with StaleSearch,
  usehooks-ts, SWR, react-redux and TanStack Query; include the documented
  react-redux zombie-child model gap as a negative control for classification.
- A new confirmed bug cannot be published in the index without a reproducible
  failing schedule on the stated version and a passing control. Every confirmed
  model gap gets a regression and an issue. After the gate is in place, complete at least three additional
  real-application/library audits, each with a known-bug or planted-defect
  regression and a passing control. Report new confirmed discoveries, the scan
  denominator and unconfirmed cases; do not require a bug to exist in each audit.

### P0.3 Runtime conformance and React 18/19 differential verification

Build on the existing scenario DSL and `--swap` tests. Separate the question
"does the model allow what React did?" from "did the bounded real runner
exercise everything the model allowed?" Preserve equality checks for the
existing exhaustive scripted scenarios, and record unobserved model behaviours
separately for sampled schedules. Treat the React version and execution mode
as inputs to one runtime, not two drifting implementations.

**Done when:**

- Every applicable scenario/version/mode cell reports the observed and allowed
  canonical trace sets (or artefacts), exact versions, mismatch direction,
  normalisation rules, schedule coverage and disposition; zero unexplained
  mismatches in the supported scripted suite, and no silently skipped or timed
  out cells counted as passing.
- Maintain an explicit difference matrix covering at least batching,
  Suspense, StrictMode, Activity, ref cleanup, deferred initial values, actions
  and effect events. For each intentional difference provide a witness or an
  explicit unsupported-version rejection. Swapping the version must fail on
  each witness marked differentiating; shared behaviour must pass on both.
- Expose that matrix and the conformance evidence through the same searchable
  index. CI records the commit, check ID, versions and artefacts so a reader can
  reproduce a single cell with one documented command.

### P0.4 Counterexample-to-JSX replay (first slice)

Define a canonical trace format at the runtime action boundary, not by parsing
human-readable logs. Capture stable instance path and generation, event or
effect identity, task identity (rather than a mutable queue index), logical
ordering and observable state; include source locations when available.
A replay adapter drives real JSX with controlled clicks, promises, timers and
stores, awaits the correct observable boundaries, and checks the violated
property. If the model allowed an order real React cannot produce, classify the
trace as unreproduced or a model gap; never force React to imitate the model.

**Done when:**

- Starting with StaleSearch and MissedUpdate, one command produces a trace
  artefact and turns it into an executable test of the original JSX. The
  vulnerable case fails the named assertion and the repaired/control case
  passes, with the same input schedule on each applicable React version.
- Replay reports the first diverging observable state and the responsible
  component/source location, or an explicit unsupported step; it never
  silently drops steps. Include replay results in P0.2 evidence.

## P1: Verify complete application slices

Build on the P0 runtime contracts, trace format and evidence. The target is a
developer workflow from source to model to a real regression, not a new
collection of handwritten React implementations.

### P1.1 TypeScript-to-TLA+ extraction

Start with an explicit, supported TypeScript/JSX subset: function components,
typed props, local state and reducers, effects with dependency and cleanup
functions, event handlers, bounded async tasks and custom hooks. Lower into
the P0 component contracts with a source map from model actions and fields
back to source spans. Separate application properties supplied by the developer
from generated behaviour. Require explicit finite domains and contracts for
external calls; refuse unsupported JavaScript features or report exactly what
was abstracted. Use the existing skill to guide migration and explain failures,
not as an unverified replacement for the extractor.

**Done when:** deterministic extraction of at least 10 fixtures (including
three multi-component examples and two custom hooks), each with a declared
supported subset, bounds and source map. For the fixtures with hand-written
models, compare reachable observations, verdicts and replayable witnesses under
identical bounds on both React versions. Re-run the P0 fixed/buggy controls end
to end; unsupported constructs have golden refusal tests. Benchmark the skill
on a frozen corpus ([#63](https://github.com/soasme/React.tla/issues/63)),
reporting correct models, real bugs found, false claims and explicit refusals
separately, rather than treating any model that runs as a success.

### P1.2 Frontend/backend end-to-end verification

Make a typed, explicit boundary for requests, responses, store subscriptions,
server state and messages. Compose the frontend runtime with a separately
authored backend state machine and a network/environment model that permits
delays, reordering, retry, duplicate delivery and failure within declared
bounds. Permit multiple client roots only with explicit root identity and shared
protocol state; do not merge their React scheduling queues into one implicit
client. Define what a server action, acknowledged write or stale response
means at the boundary. Start with ordinary HTTP and async data before
streaming server rendering or server components.

**Done when:** one runnable application with two clients (e.g. an optimistic
CRUD list) and a real test backend has a shared formal contract. Check at least
three end-to-end invariants (no stale overwrite, acknowledged writes survive
retry, and no duplicate effect of a request), plus a bounded progress property
under stated delivery/fairness assumptions. Inject at least two protocol or
client defects and replay their counterexamples against the real application
and backend; corrected variants pass within the same bounds. Record gaps,
including whether streaming, time or unsupported server behaviours were
abstracted, rather than claiming whole-stack correctness.

### P1.3 Extend replay and the runtime boundary

Support real library components and composed trees, nested effects, transitions,
Suspense and Activity, shared request completion, external listeners and
server events. Use schedule minimisation that preserves the violated property.
Keep action identity stable even when logs are disabled; reconstruct traces
from the failing model run rather than adding unbounded history to every state.

**Done when:** at least 10 existing confirmed findings across five libraries
are replayed automatically, with corresponding controls; the original and
minimised schedules reproduce the same named failure. Every unsupported event
is visible in the evidence. Provide a documented way to add a replay adapter
for a new component, library or protocol without modifying core React
scheduling.

### P1.4 State-space reduction and performance

Measure before optimising: pin model/config, versions, hardware, worker count,
trace settings and exact bounds. Freeze a representative set of P0 fixtures and P1 application slices before
optimising; track distinct states, transitions, wall time, peak memory and
verdict. Investigate canonical identities, finite abstract values,
component-local dependency analysis and commuting independent actions.
Distinguish exact reductions, sound over-approximations and merely bounded
searches. Never drop an interleaving relevant to a property for speed; where
liveness or fairness preservation has not been established, disable the
reduction for those properties.

**Done when:** publish a baseline of at least 10 models with a small
exhaustively checked reference configuration each. Compare reduced and
unreduced searches on the same inputs, including planted bugs and fixed
controls, with verdict agreement and reconstructible counterexamples.
For the larger composed fixtures target at least a 2x median reduction in
explored states on a fixed benchmark subset, with no more than 10% median
wall-time regression on the small reference suite (report raw results and
variance). If a target is not reached, record it rather than weakening the
bounds or excluding hard cases. Resource-limit outcomes are not passes.

## P2: Machine-checked semantic foundations

Move from confidence in examples to checked statements about the runtime.
The empirical reference is still real React; formal proofs establish what
follows from the stated React.tla semantics and assumptions, not that the
React source code implements every rule.

### P2.1 Prove the semantic core and composition laws

Define a small formal transition relation for the P0 supported subset, with
an explicit observation function and version/mode parameters. Bind it to
the actual React.tla operators (a checked translation or refinement relation),
not an unrelated hand-written state machine. Use a machine-checked proof
system to establish the basic invariant obligations for initiality and
preservation. Start with keyed identity, generation isolation, queue/update
ordering, and one effect lifecycle theorem. Then prove a composition theorem
for independently specified components under explicit shared-world assumptions.

**Done when:** a reproducible CI proof job verifies at least five named
theorems (including a composition or refinement theorem) tied to pinned
runtime definitions, with the assumptions and trusted dependencies listed
and no admitted obligations in that theorem set. Mutating a relevant runtime
rule must invalidate the corresponding proof or checked translation. Document
the exact semantic fragment; keep completeness of the React implementation
and unsupported APIs out of the claim.

### P2.2 Verify the verification pipeline

Prove that selected extraction rules preserve source semantics within their
supported subset and that selected state-space reductions preserve the stated
properties. Prove safety transfer from the abstract/runtime model to the
defined source/protocol relation under explicit assumptions; extend to
fairness and liveness only where justified. Keep counterexamples connected
to the executable replay and conformance evidence.

**Done when:** one end-to-end slice from P1 has checked extraction/refinement
and one nontrivial reduction-preservation proof, with a rerunnable proof,
model and replay bundle at a pinned revision. At least one changed source
rule and one invalid reduction are rejected by the corresponding checks.
Clearly separate proved facts, empirical conformance and finite model verdicts
in the published evidence.

## Release and issue backlog

P0–P2 are priorities and completion gates, not fixed release dates. Keep the
existing [release milestones](https://github.com/soasme/React.tla/milestones)
and split the work into issues and PRs. Do not reopen work already completed
on main (including insertion effects, effect events and flushSync). Track
remaining open implementation issues through their current milestones; their
closure is not itself proof that the P0–P2 gates are met.

### 0.4.0: events, effects and refs

* Environment, listeners, tasks and ordering: [#40](https://github.com/soasme/React.tla/issues/40), [#43](https://github.com/soasme/React.tla/issues/43), [#47](https://github.com/soasme/React.tla/issues/47), [#75](https://github.com/soasme/React.tla/issues/75), [#83](https://github.com/soasme/React.tla/issues/83), [#84](https://github.com/soasme/React.tla/issues/84), [#85](https://github.com/soasme/React.tla/issues/85), [#94](https://github.com/soasme/React.tla/issues/94), [#103](https://github.com/soasme/React.tla/issues/103).
* Rendering, identities, class callbacks and parent setters: [#41](https://github.com/soasme/React.tla/issues/41), [#46](https://github.com/soasme/React.tla/issues/46), [#76](https://github.com/soasme/React.tla/issues/76), [#80](https://github.com/soasme/React.tla/issues/80), [#96](https://github.com/soasme/React.tla/issues/96), [#110](https://github.com/soasme/React.tla/issues/110), [#111](https://github.com/soasme/React.tla/issues/111), [#128](https://github.com/soasme/React.tla/issues/128).
* Commit/effect scheduling, errors and store notifications: [#71](https://github.com/soasme/React.tla/issues/71), [#74](https://github.com/soasme/React.tla/issues/74), [#79](https://github.com/soasme/React.tla/issues/79), [#82](https://github.com/soasme/React.tla/issues/82), [#97](https://github.com/soasme/React.tla/issues/97), [#102](https://github.com/soasme/React.tla/issues/102), [#119](https://github.com/soasme/React.tla/issues/119), [#146](https://github.com/soasme/React.tla/issues/146).

### 0.5.0: async data, Suspense and the server

* Async results, reducers, promises and servers: [#49](https://github.com/soasme/React.tla/issues/49), [#50](https://github.com/soasme/React.tla/issues/50), [#52](https://github.com/soasme/React.tla/issues/52), [#53](https://github.com/soasme/React.tla/issues/53), [#61](https://github.com/soasme/React.tla/issues/61), [#62](https://github.com/soasme/React.tla/issues/62).
* Classes, DOM and component identity: [#66](https://github.com/soasme/React.tla/issues/66), [#67](https://github.com/soasme/React.tla/issues/67), [#69](https://github.com/soasme/React.tla/issues/69), [#81](https://github.com/soasme/React.tla/issues/81), [#98](https://github.com/soasme/React.tla/issues/98), [#113](https://github.com/soasme/React.tla/issues/113), [#118](https://github.com/soasme/React.tla/issues/118), [#126](https://github.com/soasme/React.tla/issues/126).
* Stores, refs and captured state: [#70](https://github.com/soasme/React.tla/issues/70), [#86](https://github.com/soasme/React.tla/issues/86), [#101](https://github.com/soasme/React.tla/issues/101), [#108](https://github.com/soasme/React.tla/issues/108), [#120](https://github.com/soasme/React.tla/issues/120).
* External events, timers and inter-instance messages: [#87](https://github.com/soasme/React.tla/issues/87), [#91](https://github.com/soasme/React.tla/issues/91), [#92](https://github.com/soasme/React.tla/issues/92), [#114](https://github.com/soasme/React.tla/issues/114), [#115](https://github.com/soasme/React.tla/issues/115), [#116](https://github.com/soasme/React.tla/issues/116), [#117](https://github.com/soasme/React.tla/issues/117), [#127](https://github.com/soasme/React.tla/issues/127), [#131](https://github.com/soasme/React.tla/issues/131).
* Skill evaluation: [#63](https://github.com/soasme/React.tla/issues/63).

### Other scheduled semantic gaps

* World-aware initialisation, time, identity and hidden trees: [#37](https://github.com/soasme/React.tla/issues/37), [#38](https://github.com/soasme/React.tla/issues/38), [#39](https://github.com/soasme/React.tla/issues/39), [#138](https://github.com/soasme/React.tla/issues/138).

* External events and tasks are already in review ([#147](https://github.com/soasme/React.tla/pull/147)); evaluate the merged behaviour and remaining gaps before implementing another path.

## Not planned (current scope)

* React Server Components and the Flight wire protocol. React does not ship a
  standalone, bundler-free RSC runtime or router in `react` and `react-dom`,
  and client-server action races are already expressible with `Action`, `Task`,
  `world` and `Env`; see [docs/server-components.md](docs/server-components.md).
* `useDebugValue` and `<Profiler>` unless a property needs their behaviour.
* React before 18, untested minor and patch versions without conformance
  evidence, experimental APIs before a stable release.
* React Native and other renderers, pixel-accurate layout, styles or animation.
  Model browser observations as explicit environment inputs instead.
* Unbounded physical time, arbitrary TypeScript/JavaScript evaluation, or
  claims of full React conformance from a finite model. Model time as explicit
  ordered, bounded transitions when needed.
* Automatically filing upstream bugs without reproduction and review.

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


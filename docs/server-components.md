# React Server Components

Not planned for `React.tla` core. React does not ship a standalone,
bundler-free Server Components runtime or router in `react` and `react-dom`.
Timing bugs in Server Components apps are either client-side Suspense and
action races that `React.tla` already covers, or framework-specific transport
and revalidation rules.

## What a model would have to say

### What runs where

A Server Components app has two module graphs and two trees. Server components
may be `async`, read server state, and use `React.cache`. They have no hooks,
effects, refs, context consumers, or event handlers. Client components are
marked `"use client"`. They hold hooks, effects, refs, context, and handlers,
and they also run during server HTML generation when SSR is combined with
Server Components.

Server components do not re-render in place on the client. Updating them
requires a server re-render, such as a router refresh, that returns a new
Flight element tree. The client reconciles that tree against the live fiber
tree and keeps client state at matching paths and keys.

A server component can render a client component and pass already-evaluated
server subtrees as props, such as `children`. A client component cannot import
or invoke a server component directly.

### What is serialised

Unlike `renderToString` and `renderToPipeableStream`, a Server Components
renderer produces a streamed Flight tree rather than HTML. Values that can
cross the server-to-client boundary include host elements, text, client module
references with serialisable props, plain data structures, `FormData`, promises
passed down to `use()` under `<Suspense>`, and opaque Server Action references.
Promises passed across the boundary stream their settled values lazily.

Non-serialisable values fail on the server when passed to a client component.
Those include ordinary functions and callbacks, class instances, refs, DOM
nodes, and closures over server state. When a refetch arrives, reconciling the
new Flight tree updates the props of existing client instances without
unmounting them if their type and key match.

### Server actions

A `"use server"` function is called from a client handler, `<form action={...}>`,
`startTransition`, or `useActionState`. Arguments are serialised to the server,
the server mutates state, and the server returns a result or an updated Flight
tree.

React defines the client hooks (`useTransition`, `useActionState`,
`useOptimistic`, `useFormStatus`) and wire encoding (`encodeReply` and
`decodeReply`). It does not define whether concurrent Server Actions run in
parallel or in a queue, how `revalidatePath` or `revalidateTag` triggers a
Flight refetch, or whether the new tree rides on the action response or a
second request. Each framework chooses those rules.

## What conformance testing would compare

The conformance runner in `tests/conformance/` pins `react` and `react-dom`
only (18.3.1 and 19.3.1). It compares the model's exact log set against real
React across `plain`, `strict`, and `prod` modes.

React 18.3.1 has no stable Server Components runtime. React 19.3.1 ships
`react.react-server.js` and `react-dom.react-server.js`, which require Node's
`--conditions=react-server` in a separate module graph from `react-dom/client`.
Neither package includes a Flight serializer or deserializer.

Running real Server Components in `tests/conformance/react.mjs` would require
adding a bundler-tied `react-server-dom-*` package (such as
`react-server-dom-webpack`, `react-server-dom-esm`, or
`react-server-dom-parcel`), running two separate module graphs with a generated
client and server manifest, and writing a custom router and action transport.
Any conformance comparison of Server Action ordering, refresh timing, or
revalidation would then compare the model against our own test transport rather
than against React itself.

## Why not planned

- **Prove it on the real thing.** Every semantic rule in `modules/React*.tla`
  is checked against real `react` and `react-dom` in `tests/conformance/`.
  Without a standalone Server Components runtime in `react` and `react-dom`, a
  built-in model would bake in unverified framework assumptions.
- **Solve the right problem.** The client-side APIs used with Server Components
  (`Suspense`, `StreamHydrate`, `StartTransition`, `Action`, `UseOptimistic`,
  `UseActionState`, `Form`, and `UseFormStatus`) are already modelled. Protocol
  races around Server Actions (out-of-order responses, stale overwrites,
  optimistic rollbacks, and refetch races) are already expressible using
  `Action`, `Task`, `WithOutcomes`, `world`, and `Env`. This matches the HTTP
  and async data plan in [ROADMAP.md](../ROADMAP.md).
- **Keep the core small and fast.** Adding a second async server render tree,
  Flight serialisation checks, and module manifests would enlarge the runtime
  for React 19 only without matching any specific framework's router.

## Modelling server-component apps today

- Model a Server Action as an `Action` inside `StartTransition` or `Form`, or
  as a `Task` with `WithOutcomes`, reading and mutating server state in `world`.
- Model a router refresh or revalidation as a `Task` or `Env` transition that
  updates server-derived fields in `world` (read by components through props or
  `UseSyncExternalStore`), keeping existing client component state intact.
- Model streamed server data read by `use()` under `<Suspense>` with
  `SuspendOn` and `Resolve`, or with `StreamHydrate` for streamed server HTML.
- Catch non-serialisable boundary bugs statically with types or build checks
  rather than with a state-space model checker.

## When to revisit

Revisit this decision if both of the following happen:

1. React ships a stable, bundler-independent Server Components and Flight
   runtime inside `react` and `react-dom` that `tests/conformance/` can run
   directly without framework glue.
2. Real bugs appear in React's own Flight reconciliation semantics rather than
   in a specific framework's router or in client-server request ordering that
   `Action`, `Task`, and `world` already express.

---
name: react-tla
description: Model-checks a React 18 or 19 component or hook with React.tla (TLA+) and the Manyan checker. It writes a model, states what must always be true, runs it, and explains the counterexample in React terms. Use when the user asks to model-check, formally verify or find timing bugs in React code, such as stale closures, responses that arrive out of order, effects that leak or are not cleaned up, updates that get lost, or StrictMode, Suspense and transition behaviour, and when a React bug only happens sometimes.
license: MIT
compatibility: Needs git, network access to GitHub, and Manyan 0.38.0 (the skill installs it).
---

# Model-check React with React.tla

You translate the user's component into TLA+, and Manyan tries every order of
clicks, responses and renders within bounds you set. Do all the steps. A bug
you see by reading the code is a guess until the checker shows the order of
events that causes it.

## 1. Set up

Run `manyan version 2>&1 | head -1`. It must print `manyan version 0.38.0`.
If it does not, install that version beside what the user has, and use it by
its full path:

```sh
curl -fsSL https://manyan.julin.ai/install.sh |
  MANYAN_VERSION=0.38.0 MANYAN_INSTALL_DIR="$HOME/.local/manyan-0.38.0" sh
"$HOME/.local/manyan-0.38.0/manyan" version 2>&1 | head -1
```

Without `sh` (Windows), use `npx -y @soasme/manyan-cli@0.38.0` as the command.

In the user's project, make a directory for the model, such as `tla/`, and run
there:

```sh
manyan -add https://github.com/soasme/React.tla
```

It writes `tlasm.json`, `tlasm.lock` and `tlasm_modules/`. Keep the first two in
version control and ignore `tlasm_modules/`.

If a parent directory has a `tlasm.json`, this command changes that one. For
the model to have its own, first write `{ "tlasm": 1, "dependencies": {} }`
to `tlasm.json` in the model directory.

## 2. Read the code, then the model's limits

Read the component, its custom hooks, its children, and what it calls (the
store, the API client). Note each `useState`, `useReducer`, ref, effect with its
dependencies and cleanup, handler, and `await`. Take `ReactMajor` from the
installed `react` version and `StrictMode` from whether the app uses
`<StrictMode>`.

Then check that React.tla models all of it. Read "What is modelled" in the
README of the version `tlasm.lock` names:
`https://raw.githubusercontent.com/soasme/React.tla/<tag>/README.md`. In 0.2.0
these are **not** modelled: streaming server rendering, Suspense in a server
render, server components, `forwardRef` and `useImperativeHandle`,
DOM containers of portals, `<Activity>`, `useFormStatus` and form actions, errors thrown by
effects and handlers, DOM behaviour such as focus and layout, and of class
components `PureComponent`, `forceUpdate`, the callback of `setState`,
`getSnapshotBeforeUpdate`, `contextType` and refs to an instance. The README
is the authority. If the code depends on one of these, tell the user, and
either check only the part that does not or stop. Do not invent an
approximation and report it as React's behaviour.

## 3. Write the model

Read [references/api.md](references/api.md), copy
[assets/Component.tla](assets/Component.tla) and
[assets/Component.cfg](assets/Component.cfg) under the component's name, and
change them. [references/example.md](references/example.md) walks through one
component from JSX to confirmed bug. Check
[references/mistakes.md](references/mistakes.md) before you run.

* `View` is the render, `Hooks` the initial state, `Act` every effect, cleanup,
  handler and continuation after an `await`, `Task` the work in flight, and
  `World` everything outside React.
* Model the code as it is written, bug or not. Do not add the fix you have in
  mind.
* Put the source line next to each case of `Act`, in a comment.

## 4. State the guarantees

Ask what the user expects to be true, or infer it from the code and say which
you inferred. Write each as an invariant, in words first: "when nothing is in
flight, the list shows the server's items", "the tab title names the page on
screen". Include what must hold at rest (`Quiescent /\ tasks = <<>>`) and what
must never happen at all.

Keep the bounds small: two or three clicks, two or three values, `Bounded` on
mounts and tasks. Most timing bugs need two of something.

## 5. Run

```sh
manyan -noGenerateSpecTE Component.tla
```

`-noGenerateSpecTE` keeps trace files out of the project. Exit status 0 is no
error, 12 is a violated invariant. Anything else is an error in the model. Fix
it and run again.

* A pass says only "no violation within these bounds". First see that the
  check can fail. Break a line of the model, or assert something false such as
  that the screen never changes, and run again. Then tell the user the bounds,
  the invariants, and what you left out of the model.
* A search that does not finish has a count that grows without limit. Bound
  it.

## 6. Explain and confirm

Read the counterexample from the top. `ALIAS Brief` in the template prints the
screen, the tasks and the world in each state. With `Trace = TRUE`, `log` lists
renders (`render`) and effects (`P+` setup, `P-` cleanup, `L+`, `L-` for layout
effects).

Tell the user the story in their terms: what the user of the app clicks, which
request returns first, which closure holds which old value, what the screen
shows and what it should show, with the source line of each step.

Before you call it a bug, confirm it against the real code. Write a test in
the project's test runner that renders the real component, controls each
promise or timer, and replays the same order.
[references/example.md](references/example.md) has one. If the real code does
not fail, the model is wrong. Find the difference, fix the model and run
again. If you cannot run a test, say that the bug is not confirmed.

Last, suggest the fix in the user's code. Put the same fix in the model, run it,
and report that the invariant holds, with the bounds.

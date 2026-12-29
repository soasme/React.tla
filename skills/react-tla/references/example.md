# A worked example

## The component

```js
function Search() {
  const [query, setQuery] = useState(1);
  const [results, setResults] = useState(0);
  useEffect(() => {
    fetchResults(query).then(setResults);
  }, [query]);
  return <button onClick={() => setQuery(query + 1)}>{results}</button>;
}
```

## What must hold

Once every response is in, the results on screen are those of the current query.

## The model

It is `examples/StaleSearch.tla` with `StaleSearch.cfg`, at
`https://raw.githubusercontent.com/soasme/React.tla/<tag>/examples/`. Fetch
both and read them beside this table.

| in the component | in the model |
|---|---|
| the value `query` stands for the response | `World` needs nothing |
| the two `useState` calls | `Hooks` starts `query` at 1 and `results` at 0 |
| the effect with `[query]` | `PassiveEffect("fetch", <<state.query>>)` |
| the button | the event `"next"`, offered while `query < 3`, the bound |
| `fetchResults(query)` | on `<<"setup", "fetch">>`, `Task("response", query)` |
| `.then(setResults)` | on the task, `Set(ctx.self, "results", ctx.state.query)`, with the closure's query |
| the fix's cleanup | `Cancel(Nothing(w), {response})`, behind `Fixed` |

The invariant compares `results` with `query` when `Quiescent /\ tasks = <<>>`.
Before that, a difference is only a request still in flight.

## The counterexample

With `Fixed = FALSE` the check exits 12. Its trace, in order: the component
mounts and, under StrictMode, asks for query 1 twice. The user clicks and the
effect asks for query 2. The first response for query 1 arrives, then the one
for query 2, then the second one for query 1. `results` ends at 1 while `query`
is 2.

To the user of the app, typing a second query before the first answer is back
can leave the old answer on screen.

## Confirm it on the real code

Replay that order with real React. This needs `react`, `react-dom` and `jsdom`;
use the project's test runner and JSX if it has them, and import the real
component.

```js
import assert from 'node:assert/strict';
import test from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('');
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { createElement: h, useState, useEffect, act, StrictMode } = React;

// Each request waits until the test answers it.
const requests = [];
const fetchResults = (query) => new Promise((resolve) => requests.push({ query, resolve }));

function Search() {
  const [query, setQuery] = useState(1);
  const [results, setResults] = useState(0);
  useEffect(() => {
    fetchResults(query).then(setResults);
  }, [query]);
  return h('button', { onClick: () => setQuery(query + 1) }, results);
}

test('an old response does not replace a newer one', async () => {
  const container = document.createElement('div');
  await act(() => createRoot(container).render(h(StrictMode, null, h(Search))));
  await act(() => container.querySelector('button').click());
  // The order in the counterexample: queries 1, 2 and then 1 again.
  for (const { query, resolve } of [requests[0], requests[2], requests[1]]) {
    await act(async () => resolve(query));
  }
  assert.equal(container.querySelector('button').textContent, '2');
});
```

`node --test search.test.mjs` fails with `'1'` where `'2'` is expected, so the
bug is real. To import a `.jsx` component without the project's test runner,
bundle the test with `esbuild` first. A failed test can leave React and jsdom
running, so then add `--test-force-exit --test-timeout=20000`.

## The fix

```js
  useEffect(() => {
    let ignore = false;
    fetchResults(query).then((r) => { if (!ignore) setResults(r); });
    return () => { ignore = true; };
  }, [query]);
```

The test passes, and the model with `Fixed = TRUE` finds no error with up to two
clicks.

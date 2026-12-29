// Bug 5: in development under <StrictMode>, triggerOnce fires twice if the browser reports
// after the first commit and before its passive effects have flushed.
// This replays the counterexample of `check.sh UseInView MaxEvents=1` and of
// `check.sh InViewClass MaxEvents=1`. It needs the real scheduler, so it does not use act():
// React commits the first render in one task and flushes passive effects in the next, and the
// test hands the browser's report over between the two. React 18 does not run ref callbacks
// again in StrictMode, so there the hook is not affected, as the model says.
//   node --test --test-force-exit --test-timeout=60000 ../timing.test.mjs   (in react-18/ or react-19/)
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { join } from 'node:path';
import { React, lib, setVisible, deliverNow, reactVersion, libVersion } from './harness.mjs';

const require = createRequire(join(process.cwd(), 'noop.js'));
const { createRoot } = require('react-dom/client');
const h = React.createElement;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const react19 = reactVersion.startsWith('19.');
const tag = `[React ${reactVersion}, react-intersection-observer ${libVersion}]`;

// Any passive effect in the tree makes React flush the effects of the first commit in a later task.
function Effect() { React.useEffect(() => {}, []); return null; }

function HookProbe({ calls }) {
  const { ref } = lib.useInView({ triggerOnce: true, onChange: (v) => calls.push(v) });
  return h('div', { ref, id: 'el' });
}
const classProbe = (calls) => h(lib.InView, { triggerOnce: true, onChange: (v) => calls.push(v) },
  ({ ref }) => h('div', { ref, id: 'el' }));
const hookProbe = (calls) => h(HookProbe, { calls });

async function run(make, strict) {
  globalThis.IS_REACT_ACT_ENVIRONMENT = false;
  const calls = [];
  const container = document.createElement('div');
  document.body.append(container);
  const root = createRoot(container);
  root.render(h(strict ? React.StrictMode : React.Fragment, null, make(calls), h(Effect)));
  while (!container.querySelector('#el')) await sleep(0);   // committed; its passive effects have not run
  setVisible(container.querySelector('#el'), true);
  deliverNow();                                              // the browser reports: in view
  const afterReport = [...calls];
  await sleep(50);                                           // passive effects flush; StrictMode runs them again
  deliverNow();                                              // the browser reports what the second observation has
  root.unmount();
  await sleep(10);
  container.remove();
  return { afterReport, calls };
}

test(`${tag} <InView triggerOnce> under StrictMode calls onChange(true) twice`, async () => {
  const { afterReport, calls } = await run(classProbe, true);
  assert.deepEqual(afterReport, [true]);
  assert.deepEqual(calls, [true, true], 'BUG: componentDidMount runs again and observes the element again');
});

test(`${tag} control: <InView triggerOnce> without StrictMode calls onChange(true) once`, async () => {
  const { calls } = await run(classProbe, false);
  assert.deepEqual(calls, [true]);
});

test(`${tag} useInView triggerOnce under StrictMode ${react19 ? 'calls onChange(true) twice' : 'calls onChange(true) once (React 18 does not run ref callbacks again)'}`, async () => {
  const { afterReport, calls } = await run(hookProbe, true);
  assert.deepEqual(afterReport, [true]);
  if (react19) assert.deepEqual(calls, [true, true], 'BUG: the ref callback runs again and observes the element again');
  else assert.deepEqual(calls, [true]);
});

test(`${tag} control: useInView triggerOnce without StrictMode calls onChange(true) once`, async () => {
  const { calls } = await run(hookProbe, false);
  assert.deepEqual(calls, [true]);
});

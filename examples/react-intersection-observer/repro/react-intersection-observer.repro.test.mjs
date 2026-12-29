// Replays the counterexamples of ../UseInView.tla and ../InViewClass.tla against the
// published react-intersection-observer package (node_modules, 11.0.1) in real React.
// Run it from react-18/ or react-19/:
//   node --test --test-force-exit --test-timeout=60000 ../react-intersection-observer.repro.test.mjs
// Each test is run with and without <StrictMode>. A test PASSES when the bug is
// reproduced, and its name says what is wrong, so the suite is green while the bug
// is there and goes red when the library fixes it. Tests named `control:` run the same
// steps without the cause and show the correct behaviour.
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  React, render, act, cleanup, lib, setVisible, deliver, observedTargets, resetObservers,
  reactVersion, libVersion,
} from './harness.mjs';

const h = React.createElement;

// Hook components. `log` records what the component was told.
function InViewProbe({ log, options }) {
  const { ref, inView } = lib.useInView({ ...options, onChange: (v) => log.calls.push(v) });
  log.inView = inView;
  return h('div', { ref });
}
function OnInViewProbe({ log, options }) {
  const ref = lib.useOnInView((v) => log.calls.push(v), options);
  return h('div', { ref });
}
function ClassProbe({ log, threshold, options }) {
  return h(lib.InView, { ...options, threshold, onChange: (v) => log.calls.push(v) },
    ({ ref, inView }) => { log.inView = inView; return h('div', { ref }); });
}

const newLog = () => ({ calls: [], inView: undefined });
const wrap = (strict, el) => (strict ? h(React.StrictMode, null, el) : el);

for (const strict of [false, true]) {
  const tag = `[React ${reactVersion}, react-intersection-observer ${libVersion}, StrictMode ${strict ? 'on' : 'off'}]`;
  const setup = () => {
    const log = newLog();
    return { log };
  };
  const cleanUp = async () => { cleanup(); await deliver(); resetObservers(); };

  // ---- Bug 1: triggerOnce is forgotten when the ref callback changes ----
  for (const [name, Probe] of [['useInView', InViewProbe], ['useOnInView', OnInViewProbe]]) {
    test(`${tag} ${name} with triggerOnce calls back again after an option changes`, async () => {
      const { log } = setup();
      const view = render(wrap(strict, h(Probe, { log, options: { triggerOnce: true, threshold: 0 } })));
      const el = view.container.firstChild;
      setVisible(el, true);
      await deliver();
      assert.deepEqual(log.calls, [true], 'fired once, as triggerOnce says');
      assert.equal(observedTargets(), 0, 'and stopped observing');
      view.rerender(wrap(strict, h(Probe, { log, options: { triggerOnce: true, threshold: 0.5 } })));
      await deliver();
      assert.deepEqual(log.calls, [true, true], 'BUG: the changed option makes it observe again, and it fires a second time');
      await cleanUp();
    });

    test(`${tag} control: ${name} with triggerOnce fires once when no option changes`, async () => {
      const { log } = setup();
      const view = render(wrap(strict, h(Probe, { log, options: { triggerOnce: true, threshold: 0 } })));
      setVisible(view.container.firstChild, true);
      await deliver();
      view.rerender(wrap(strict, h(Probe, { log, options: { triggerOnce: true, threshold: 0 } })));
      await deliver();
      assert.deepEqual(log.calls, [true]);
      await cleanUp();
    });
  }

  test(`${tag} useInView with triggerOnce reports out of view after an option changes`, async () => {
    const { log } = setup();
    const view = render(wrap(strict, h(InViewProbe, { log, options: { triggerOnce: true, threshold: 0 } })));
    const el = view.container.firstChild;
    setVisible(el, true);
    await deliver();
    assert.equal(log.inView, true);
    setVisible(el, false);           // nobody is listening any more
    await deliver();
    assert.equal(log.inView, true, 'triggerOnce keeps inView true');
    view.rerender(wrap(strict, h(InViewProbe, { log, options: { triggerOnce: true, threshold: 0.5 } })));
    await deliver();
    assert.equal(log.inView, false, 'BUG: after an option changed, inView went back to false');
    assert.deepEqual(log.calls, [true, false]);
    await cleanUp();
  });

  test(`${tag} useInView with triggerOnce calls back again after skip goes true and false`, async () => {
    const { log } = setup();
    const o = (skip) => ({ triggerOnce: true, skip });
    const view = render(wrap(strict, h(InViewProbe, { log, options: o(false) })));
    setVisible(view.container.firstChild, true);
    await deliver();
    view.rerender(wrap(strict, h(InViewProbe, { log, options: o(true) })));
    view.rerender(wrap(strict, h(InViewProbe, { log, options: o(false) })));
    await deliver();
    assert.deepEqual(log.calls, [true, true], 'BUG: observes again when skip is turned off');
    await cleanUp();
  });

    // ---- Bug 3: a changed option replays the first entry to onChange ----
  test(`${tag} useInView calls onChange(true) again when an option changes while the element stays in view`, async () => {
    const { log } = setup();
    const view = render(wrap(strict, h(InViewProbe, { log, options: { threshold: 0 } })));
    setVisible(view.container.firstChild, true);
    await deliver();
    assert.deepEqual(log.calls, [true]);
    view.rerender(wrap(strict, h(InViewProbe, { log, options: { threshold: 0.5 } })));
    await deliver();
    assert.deepEqual(log.calls, [true, true], 'BUG: in view before and after, and onChange(true) is called again');
    await cleanUp();
  });

  test(`${tag} useInView calls onChange(false) when an option changes while the element stays out of view`, async () => {
    const { log } = setup();
    const view = render(wrap(strict, h(InViewProbe, { log, options: { threshold: 0 } })));
    await deliver();
    assert.deepEqual(log.calls, [], 'the very first false is ignored, as documented');
    view.rerender(wrap(strict, h(InViewProbe, { log, options: { threshold: 0.5 } })));
    await deliver();
    assert.deepEqual(log.calls, [false], 'BUG: out of view before and after, and onChange(false) is called');
    await cleanUp();
  });

  test(`${tag} control: useInView does not call onChange again when no option changes`, async () => {
    const { log } = setup();
    const view = render(wrap(strict, h(InViewProbe, { log, options: { threshold: 0 } })));
    setVisible(view.container.firstChild, true);
    await deliver();
    view.rerender(wrap(strict, h(InViewProbe, { log, options: { threshold: 0 } })));
    await deliver();
    assert.deepEqual(log.calls, [true]);
    await cleanUp();
  });

  // ---- Bug 2: <InView> observes again whenever the parent renders a new threshold array ----
  test(`${tag} <InView threshold={[0, 1]}> calls onChange again, with nothing changed, each time the parent renders`, async () => {
    const log = newLog();
    const view = render(wrap(strict, h(ClassProbe, { log, threshold: [0, 1], options: {} })));
    setVisible(view.container.firstChild, true);
    await deliver();
    assert.deepEqual(log.calls, [true]);
    for (let i = 0; i < 3; i++) {
      view.rerender(wrap(strict, h(ClassProbe, { log, threshold: [0, 1], options: {} })));  // a new array, equal contents
      await deliver();
    }
    assert.deepEqual(log.calls, [true, true, true, true], 'BUG: onChange(true) after every render of the parent');
    await cleanUp();
  });

  test(`${tag} control: <InView> with the same array object does not call onChange again`, async () => {
    const log = newLog();
    const thr = [0, 1];
    const view = render(wrap(strict, h(ClassProbe, { log, threshold: thr, options: {} })));
    setVisible(view.container.firstChild, true);
    await deliver();
    for (let i = 0; i < 3; i++) {
      view.rerender(wrap(strict, h(ClassProbe, { log, threshold: thr, options: {} })));
      await deliver();
    }
    assert.deepEqual(log.calls, [true]);
    await cleanUp();
  });

  test(`${tag} <InView triggerOnce threshold={[0, 1]}> leaves "once" when the parent renders`, async () => {
    const log = newLog();
    const opts = { triggerOnce: true };
    const view = render(wrap(strict, h(ClassProbe, { log, threshold: [0, 1], options: opts })));
    const el = view.container.firstChild;
    setVisible(el, true);
    await deliver();
    assert.deepEqual(log.calls, [true]);
    setVisible(el, false);
    await deliver();
    view.rerender(wrap(strict, h(ClassProbe, { log, threshold: [0, 1], options: opts })));
    await deliver();
    assert.equal(log.inView, false, 'BUG: after a render of the parent, the "once" element reports out of view');
    assert.deepEqual(log.calls, [true, false]);
    await cleanUp();
  });
}

// ---- Bug 4: a second subscriber to an observed element is not told where it stands ----
// This is observe(), the function the package exports, without React. A browser's
// IntersectionObserver ignores observe() on a target it has, so its initial entry
// goes to the callbacks that were there when it was computed.
test(`[react-intersection-observer ${libVersion}] observe(): a callback added later to an element in view is not called`, async () => {
  const el = document.createElement('div');
  document.body.append(el);
  const first = [], second = [], early = [];
  const stop1 = lib.observe(el, (v) => first.push(v), { threshold: 0 });
  const stopEarly = lib.observe(el, (v) => early.push(v), { threshold: 0 });
  setVisible(el, true);
  await deliver();
  assert.deepEqual(first, [true]);
  assert.deepEqual(early, [true], 'control: a callback added before the browser looked is told');
  const stop2 = lib.observe(el, (v) => second.push(v), { threshold: 0 });
  await deliver();
  assert.deepEqual(second, [], 'BUG: the element is in view, and the new callback is never told');
  setVisible(el, false);
  await deliver();
  assert.deepEqual(second, [false], 'it hears only the next change');
  stop1(); stopEarly(); stop2();
  assert.equal(observedTargets(), 0);
  el.remove();
  resetObservers();
});

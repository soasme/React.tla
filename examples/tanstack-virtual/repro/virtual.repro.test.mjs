// Replays the counterexample of ../FollowOnAppend.tla against the published
// @tanstack/react-virtual 3.15.5 (and @tanstack/virtual-core 3.22.3) in real React.
// Run it from react-18/ or react-19/:
//   node --test --test-force-exit --test-timeout=60000 ../virtual.repro.test.mjs
// Each test is run with and without <StrictMode>. A test PASSES when the bug is
// reproduced, and its name says what is wrong, so the suite is green while the bug
// is there and goes red when the project fixes it. The tests named `control:` run
// the same steps without the cause and show the correct behaviour.
import test from 'node:test';
import assert from 'node:assert/strict';
import { React, render, act, cleanup, rv, fakeScroller, fakeResizeObserver, reactVersion, rvVersion } from './harness.mjs';

const h = React.createElement;
const sleep = (ms = 30) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });
const ROW = 20;      // every row is 20px high; the scroll element is 100px high

// <List count/> uses useVirtualizer with anchorTo 'end' and followOnAppend. <App> holds
// `count`, and renders a sibling after the list that suspends for the new count, as a
// component that waits for the data of the appended rows does.
function mountApp(strict, { suspendOnAppend }) {
  fakeResizeObserver();
  const state = { scroller: null, sc: null, v: null, setCount: null, renders: [], released: false };
  let release;
  const gate = new Promise((r) => { release = () => { state.released = true; r(); }; });
  state.release = release;

  function Sibling({ count }) {
    if (suspendOnAppend && count === 11 && !state.released) throw gate;
    return null;
  }
  function List({ count }) {
    const v = rv.useVirtualizer({
      count,
      getScrollElement: () => state.scroller,
      estimateSize: () => ROW,
      overscan: 0,
      anchorTo: 'end',
      followOnAppend: true,
    });
    state.v = v;
    state.renders.push(count);
    // The sizer: the DOM has its new height when the layout effects of this commit run.
    return h('div', { 'data-testid': 'count', ref: () => state.sc?.setContent(count * ROW) }, String(count));
  }
  function App() {
    const [count, setCount] = React.useState(10);
    state.setCount = setCount;
    return h(React.Fragment, null,
      h('div', { ref: (el) => {
        if (el && el !== state.scroller) { state.scroller = el; state.sc = fakeScroller(el); state.sc.setContent(10 * ROW); }
      } }),
      h(List, { count }),
      h(React.Suspense, { fallback: 'loading' }, h(Sibling, { count })));
  }
  const tree = strict ? h(React.StrictMode, null, h(App)) : h(App);
  const view = render(tree);
  state.shown = () => view.container.querySelector('[data-testid=count]').textContent;
  return state;
}

for (const strict of [false, true]) {
  const tag = `React ${reactVersion}, @tanstack/react-virtual ${rvVersion}, StrictMode ${strict ? 'on' : 'off'}`;

  test(`[${tag}] a follow decided by a render React dropped scrolls the list to its end`, async () => {
    const app = mountApp(strict, { suspendOnAppend: true });
    await sleep();
    await act(async () => { app.sc.userScroll(100); });   // the user is at the end: 200px of rows, 100px high
    await sleep();
    // The app appends a row inside a transition. The list renders with count 11 and the
    // sibling suspends, so React drops that render and keeps showing 10 rows.
    await act(async () => { React.startTransition(() => app.setCount(11)); });
    await sleep();
    assert.equal(app.shown(), '10', 'the append has not been committed');
    // The user scrolls up. The list renders again, for the 10 rows that are on screen.
    await act(async () => { app.sc.userScroll(80); });
    await sleep(200);
    assert.equal(app.shown(), '10', 'still 10 rows on screen: nothing was appended');
    assert.equal(app.scroller.scrollTop, 100,
      'BUG: the list went to the end although no row was appended and the user was at 80');
    app.release();
    await sleep(100);
    cleanup();
  });

  test(`[${tag}] control: without the dropped render the list stays where the user scrolled`, async () => {
    const app = mountApp(strict, { suspendOnAppend: false });
    await sleep();
    await act(async () => { app.sc.userScroll(100); });
    await sleep();
    await act(async () => { app.sc.userScroll(80); });
    await sleep(200);
    assert.equal(app.shown(), '10');
    assert.equal(app.scroller.scrollTop, 80);
    cleanup();
  });

  test(`[${tag}] control: an append that commits while the user is at the end follows it`, async () => {
    const app = mountApp(strict, { suspendOnAppend: false });
    await sleep();
    await act(async () => { app.sc.userScroll(100); });
    await sleep();
    await act(async () => { React.startTransition(() => app.setCount(11)); });
    await sleep(200);
    assert.equal(app.shown(), '11');
    assert.equal(app.scroller.scrollTop, 120, 'at the new end');
    cleanup();
  });

  test(`[${tag}] control: a dropped append render does not move a user who was never at the end`, async () => {
    const app = mountApp(strict, { suspendOnAppend: true });
    await sleep();
    await act(async () => { app.sc.userScroll(60); });
    await sleep();
    await act(async () => { React.startTransition(() => app.setCount(11)); });
    await sleep();
    await act(async () => { app.sc.userScroll(50); });
    await sleep(200);
    assert.equal(app.shown(), '10');
    assert.equal(app.scroller.scrollTop, 50);
    app.release();
    await sleep(100);
    cleanup();
  });
}

// Checked in real React only (not in the model): unmounting removes what the virtualizer attached.
for (const strict of [false, true]) {
  const tag = `React ${reactVersion}, @tanstack/react-virtual ${rvVersion}, StrictMode ${strict ? 'on' : 'off'}`;
  test(`[${tag}] control: unmount removes the scroll listeners and disconnects the ResizeObservers`, async () => {
    const ro = fakeResizeObserver();
    let scroller;
    const live = new Map();
    // As in the project's docs: the scroll element and the virtualizer are in one component.
    function App() {
      const v = rv.useVirtualizer({ count: 50, getScrollElement: () => scroller, estimateSize: () => ROW, overscan: 2 });
      return h('div', { ref: (el) => {
        if (el && el !== scroller) {
          scroller = el; fakeScroller(el);
          const add = el.addEventListener.bind(el); const del = el.removeEventListener.bind(el);
          el.addEventListener = (t, f, o) => { live.set(f, t); add(t, f, o); };
          el.removeEventListener = (t, f, o) => { live.delete(f); del(t, f, o); };
        }
      } }, v.getVirtualItems().map((i) =>
        h('div', { key: i.key, 'data-index': i.index, ref: v.measureElement }, 'row ' + i.index)));
    }
    const view = render(strict ? h(React.StrictMode, null, h(App)) : h(App));
    await sleep();
    assert.ok(ro.targets().length > 0, 'rows and the scroll element are observed');
    assert.ok(live.size > 0, 'listeners are attached');
    view.unmount();
    await sleep();
    assert.equal(ro.targets().length, 0, 'no element is observed after unmount');
    assert.equal(live.size, 0, `listeners left: ${[...live.values()]}`);
  });
}

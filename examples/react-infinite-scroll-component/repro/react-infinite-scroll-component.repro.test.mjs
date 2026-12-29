// Replays the counterexamples of ../Sentinel.tla, ../PullRefresh.tla and ../OnScroll.tla
// against the published react-infinite-scroll-component package (node_modules, 7.2.1)
// in real React. Run it from react-18/ or react-19/:
//   node --test --test-force-exit --test-timeout=60000 ../react-infinite-scroll-component.repro.test.mjs
// Each test is run with and without <StrictMode>. A test PASSES when the bug is
// reproduced, and its name and messages say what is wrong, so the suite is green while
// the bug is there and goes red when the package fixes it. Tests named `control:` run
// the same steps without the cause and show the correct behaviour.
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  React, render, act, cleanup, InfiniteScroll, setVisible, computeNow, notifyNow, deliver,
  resetObservers, liveObservers, tick, busy, reactVersion, libVersion,
} from './harness.mjs';

const h = React.createElement;
const wrap = (strict, el) => (strict ? h(React.StrictMode, null, el) : el);

// The app of the README: the list and hasMore in state, next() starts a request that the
// test answers (`log.api`). `log.nexts` counts the calls of next().
function List({ log, initial = 1, pull, height, onScroll, onCommit }) {
  const [n, setN] = React.useState(initial);
  const [hasMore, setHasMore] = React.useState(true);
  log.api = { setN, setHasMore, n, hasMore };
  React.useLayoutEffect(() => { onCommit?.(n); }, [n]);
  return h(InfiniteScroll, {
    dataLength: n, hasMore, height, onScroll,
    next: () => { log.nexts++; },
    loader: h('p', { className: 'loader' }, 'Loading'),
    endMessage: h('p', null, 'End'),
    pullDownToRefresh: !!pull, refreshFunction: pull?.refresh,
    pullDownToRefreshContent: h('h3', { className: 'pull' }, 'Pull down'),
    releaseToRefreshContent: h('h3', { className: 'release' }, 'Release'),
    pullDownToRefreshThreshold: 100,
  }, Array.from({ length: n }, (_, i) => h('div', { key: i }, `item ${i}`)));
}

const newLog = () => ({ nexts: 0, api: null });
const sentinelOf = (view) => view.container.querySelector('.infinite-scroll-component').lastElementChild;
const loaderShown = (view) => !!view.container.querySelector('.loader');

for (const strict of [false, true]) {
  const tag = `[React ${reactVersion}, react-infinite-scroll-component ${libVersion}, StrictMode ${strict ? 'on' : 'off'}]`;
  const cleanUp = async () => { cleanup(); resetObservers(); };
  const start = async (props = {}) => {
    const log = newLog();
    const view = render(wrap(strict, h(List, { log, ...props })));
    const el = sentinelOf(view);
    return { log, view, el };
  };
  // the page scrolls: the sentinel comes into view / leaves it, and the browser reports it
  const scrollTo = async (el, inView) => { setVisible(el, inView); await deliver(); };
  const answer = (log, k = 1) => act(async () => { log.api.setN((n) => n + k); });

  // ---- Bug 1: a page after which the sentinel is still in view never gets a next one ----
  test(`${tag} a short page leaves the sentinel in view and no next page is ever requested`, async () => {
    const { log, view, el } = await start();
    await scrollTo(el, true);
    assert.equal(log.nexts, 1, 'the sentinel is in view: next() is called');
    assert.ok(loaderShown(view));
    await answer(log);                      // a page too short to push the sentinel out of view
    await deliver();
    assert.equal(loaderShown(view), false);
    assert.equal(log.nexts, 1, 'BUG: hasMore is true, the sentinel is in view, and next() is not called again');
    await deliver(); await tick();
    assert.equal(log.nexts, 1, 'BUG: it stays like that');
    await cleanUp();
  });

  test(`${tag} control: the same page, then the sentinel leaves and enters the view: next() is called again`, async () => {
    const { log, el } = await start();
    await scrollTo(el, true);
    await answer(log);
    await scrollTo(el, false);
    await scrollTo(el, true);
    assert.equal(log.nexts, 2);
    await cleanUp();
  });

  // ---- Bug 2: a load that does not change dataLength leaves the guard set and the loader on ----
  test(`${tag} a next() that adds nothing (it failed) leaves the loader on and is never called again`, async () => {
    const { log, view, el } = await start();
    await scrollTo(el, true);
    assert.equal(log.nexts, 1);
    // the request fails: the app has nothing to append, hasMore stays true
    await scrollTo(el, false);
    await scrollTo(el, true);
    assert.equal(log.nexts, 1, 'BUG: the sentinel went out of view and came back, next() is not called to retry');
    assert.ok(loaderShown(view), 'BUG: the loader is still on, no request is out');
    await cleanUp();
  });

  test(`${tag} the list is replaced by one of the same length: the loader stays on and next() is never called`, async () => {
    const { log, view, el } = await start({ initial: 3 });
    await scrollTo(el, true);               // next() runs, the guard is set
    assert.equal(log.nexts, 1);
    // the app has nothing more (hasMore=false), later hasMore is true again for the same 3 items
    await act(async () => { log.api.setHasMore(false); });
    await act(async () => { log.api.setHasMore(true); });
    const el2 = sentinelOf(view);
    await scrollTo(el2, true);
    assert.equal(log.nexts, 1, 'BUG: a new sentinel is in view and next() is not called: dataLength is still 3');
    assert.ok(loaderShown(view), 'BUG: and the loader is on');
    await cleanUp();
  });

  // ---- Bug 3: dataLength changing for another reason releases the guard while a load is out ----
  test(`${tag} removing an item while a page is loading lets next() run a second time`, async () => {
    const { log, el } = await start({ initial: 3 });
    await scrollTo(el, true);
    assert.equal(log.nexts, 1, 'the first request is out');
    await act(async () => { log.api.setN((n) => n - 1); });   // the user deletes an item
    await scrollTo(el, false);
    await scrollTo(el, true);
    assert.equal(log.nexts, 2, 'BUG: the first request is not answered yet, and next() is called again');
    await cleanUp();
  });

  test(`${tag} control: without the deletion next() is not called while a page is loading`, async () => {
    const { log, el } = await start({ initial: 3 });
    await scrollTo(el, true);
    await scrollTo(el, false);
    await scrollTo(el, true);
    assert.equal(log.nexts, 1);
    await cleanUp();
  });

  // ---- Bug 4: an entry that arrives between the commit of the new data and its effects is dropped ----
  test(`${tag} an entry delivered between the commit of a page and the reset of the guard is lost`, async () => {
    globalThis.IS_REACT_ACT_ENVIRONMENT = false;       // the response is not in act(): React schedules its passive effects
    try {
      let lateEntry = false;
      const log = newLog();
      const onCommit = (n) => {
        if (n !== 2 || !lateEntry) return;
        busy(15);   // a commit that takes more than the scheduler's 5 ms slice: React yields before the passive effects
        // The layout phase of the commit is over when this microtask runs, and the passive
        // effects, in a later task, have not: the browser reports the sentinel in view now.
        queueMicrotask(() => { setVisible(log.el, true); computeNow(); notifyNow(); });
      };
      const view = render(wrap(strict, h(List, { log, onCommit })));
      await act(async () => {});
      const el = log.el = sentinelOf(view);
      setVisible(el, true); await deliver();          // next() is called, the guard is set
      assert.equal(log.nexts, 1);
      setVisible(el, false); await deliver();         // the sentinel leaves the view
      lateEntry = true;
      globalThis.IS_REACT_ACT_ENVIRONMENT = false;
      log.api.setN(2);                                 // the response arrives: a page that moves it out of view
      await tick(50);                                  // commit, then the passive effects
      assert.equal(view.container.querySelectorAll('.infinite-scroll-component > div').length >= 2, true);
      await deliver(); await tick(10);
      assert.equal(log.nexts, 1, 'BUG: the sentinel is in view, hasMore is true, no request is out, and the entry that said so was dropped');
      assert.equal(loaderShown(view), false);
    } finally { globalThis.IS_REACT_ACT_ENVIRONMENT = true; }
    await cleanUp();
  });

  test(`${tag} control: the same entry delivered after the effects runs next()`, async () => {
    globalThis.IS_REACT_ACT_ENVIRONMENT = false;
    try {
      const log = newLog();
      const view = render(wrap(strict, h(List, { log })));
      await act(async () => {});
      const el = sentinelOf(view);
      setVisible(el, true); await deliver();
      setVisible(el, false); await deliver();
      log.api.setN(2);
      await tick(50);
      setVisible(el, true); computeNow(); notifyNow(); await tick(10);
      assert.equal(log.nexts, 2);
    } finally { globalThis.IS_REACT_ACT_ENVIRONMENT = true; }
    await cleanUp();
  });

  // ---- Bug 5: only the first entry of a delivery is read ----
  test(`${tag} two entries delivered together: only the oldest is read, the sentinel in view is missed`, async () => {
    const { log, el } = await start();
    computeNow();                      // the observer's first entry: out of view
    setVisible(el, true);
    computeNow();                      // a second rendering before the notify task: in view
    notifyNow();                       // one call with both entries
    await act(async () => {});
    assert.equal(log.nexts, 0, 'BUG: the sentinel is in view and next() was not called: the callback reads ([entry]), the first');
    await cleanUp();
  });

  test(`${tag} control: the same entries delivered one at a time call next()`, async () => {
    const { log, el } = await start();
    computeNow(); notifyNow();
    setVisible(el, true);
    computeNow(); notifyNow();
    await act(async () => {});
    assert.equal(log.nexts, 1);
    await cleanUp();
  });

  // ---- Pull to refresh ----
  const mouse = (target, type, y) => act(async () => {
    target.dispatchEvent(new window.MouseEvent(type, { clientY: y, bubbles: true }));
  });

  // ---- Bug 6: after the pull has passed the threshold, moving back does not cancel it ----
  test(`${tag} pulling past the threshold and back up still says "Release" and refreshes`, async () => {
    const refresh = { calls: 0 }; const pull = { refresh: () => { refresh.calls++; } };
    const { view } = await start({ pull });
    await mouse(document, 'mousedown', 0);
    await mouse(document, 'mousemove', 150);
    assert.ok(view.container.querySelector('.release'), 'past the threshold: Release to refresh');
    await mouse(document, 'mousemove', 10);            // the user moves back: 10 px, far from 100
    assert.ok(view.container.querySelector('.release'), 'BUG: 10 px from the start, it still says "Release"');
    await mouse(document, 'mouseup', 10);
    assert.ok(refresh.calls >= 1, 'BUG: the list refreshes though the pull ended 10 px from the start');
    await cleanUp();
  });

  test(`${tag} control: a pull that stays short does not refresh`, async () => {
    const refresh = { calls: 0 }; const pull = { refresh: () => { refresh.calls++; } };
    const { view } = await start({ pull });
    await mouse(document, 'mousedown', 0);
    await mouse(document, 'mousemove', 50);
    await mouse(document, 'mouseup', 50);
    assert.equal(refresh.calls, 0);
    assert.equal(view.container.querySelector('.release'), null);
    await cleanUp();
  });

  // ---- Bug 9: refreshFunction is called inside a state updater ----
  test(`${tag} refreshFunction is called ${strict ? 'twice' : 'once'} for one pull`, async () => {
    const refresh = { calls: 0 }; const pull = { refresh: () => { refresh.calls++; } };
    await start({ pull });
    await mouse(document, 'mousedown', 0);
    await mouse(document, 'mousemove', 150);
    await mouse(document, 'mouseup', 150);
    assert.equal(refresh.calls, strict ? 2 : 1, strict ? 'BUG: the updater of setState is run twice by StrictMode, and so is refreshFunction' : 'one call outside StrictMode');
    await cleanUp();
  });

  // (StrictMode on: React 18 and 19 print nothing here, the updater is not run in a render that logs.)
  test(`${tag} a quick pull makes refreshFunction run while React renders, and update the app from there`, { skip: strict && 'the warning is not printed in StrictMode' }, async () => {
    const errors = [];
    const orig = console.error;
    console.error = (...a) => { errors.push(a.map(String).join(' ')); };
    try {
      const log = newLog();
      let setApp;
      function Host() {
        const [k, setK] = React.useState(0); setApp = setK;
        return h(List, { log, pull: { refresh: () => setK((x) => x + 1) } });
      }
      const view = render(wrap(strict, h(Host)));
      await mouse(document, 'mousedown', 0);
      // a fast flick: the move that passes the threshold and the release come before React renders
      await act(async () => {
        document.dispatchEvent(new window.MouseEvent('mousemove', { clientY: 150, bubbles: true }));
        document.dispatchEvent(new window.MouseEvent('mouseup', { clientY: 150, bubbles: true }));
      });
      const hit = errors.filter((e) => /while rendering a different component/.test(e));
      assert.ok(hit.length >= 1, 'BUG: React warns that refreshFunction updated another component while InfiniteScroll was rendering; got: ' + errors.join(' | ').slice(0, 300));
    } finally { console.error = orig; }
    await cleanUp();
  });

  // ---- Bug 7: with `height`, a release outside the container is not seen ----
  test(`${tag} releasing the mouse outside the container leaves the pull going`, async () => {
    const refresh = { calls: 0 }; const pull = { refresh: () => { refresh.calls++; } };
    const { view } = await start({ pull, height: 200 });
    const box = view.container.querySelector('.infinite-scroll-component');
    await mouse(box, 'mousedown', 0);
    await mouse(box, 'mousemove', 120);
    await mouse(document.body, 'mouseup', 120);        // the button is released outside the container
    await mouse(box, 'mousemove', 140);                // the pointer comes back, no button is down
    assert.match(box.style.transform, /translate3d\(0px, 140px/, 'BUG: the list follows the pointer with the button up');
    await mouse(box, 'mouseup', 140);                  // the next click
    assert.ok(refresh.calls >= 1, 'BUG: and a later mouseup refreshes');
    await cleanUp();
  });

  test(`${tag} control: without height the release is seen anywhere`, async () => {
    const refresh = { calls: 0 }; const pull = { refresh: () => { refresh.calls++; } };
    const { view } = await start({ pull });
    await mouse(document, 'mousedown', 0);
    await mouse(document, 'mousemove', 150);
    await mouse(document.body, 'mouseup', 150);
    await tick(5);                                       // the animation frame that resets the transform
    assert.equal(refresh.calls, strict ? 2 : 1, strict ? 'only the StrictMode double call, see the next test' : '');
    await mouse(document, 'mousemove', 140);
    assert.doesNotMatch(view.container.querySelector('.infinite-scroll-component').style.transform, /translate3d/);
    await cleanUp();
  });

  // ---- Bug 8: onScroll is called after the component is gone ----
  test(`${tag} onScroll is called after unmount`, async () => {
    const calls = [];
    const { view } = await start({ height: 200, onScroll: () => calls.push('scroll') });
    const box = view.container.querySelector('.infinite-scroll-component');
    await act(async () => { box.dispatchEvent(new window.Event('scroll')); });
    view.unmount();
    await tick(20);
    assert.deepEqual(calls, ['scroll'], 'BUG: the timer of the scroll event calls onScroll after unmount');
    await cleanUp();
  });

  test(`${tag} control: onScroll is called once the timer runs, when still mounted`, async () => {
    const calls = [];
    const { view } = await start({ height: 200, onScroll: () => calls.push('scroll') });
    const box = view.container.querySelector('.infinite-scroll-component');
    await act(async () => { box.dispatchEvent(new window.Event('scroll')); });
    await tick(20);
    assert.deepEqual(calls, ['scroll']);
    await cleanUp();
  });

  test(`${tag} onScroll is called after the app stopped passing it`, async () => {
    const calls = [];
    const log = newLog();
    const el = (onScroll) => wrap(strict, h(List, { log, height: 200, onScroll }));
    const view = render(el(() => calls.push('scroll')));
    const box = view.container.querySelector('.infinite-scroll-component');
    await act(async () => { box.dispatchEvent(new window.Event('scroll')); });
    view.rerender(el(undefined));
    await tick(20);
    assert.deepEqual(calls, ['scroll'], 'BUG: onScroll was removed from the props, and still called');
    await cleanUp();
  });
}

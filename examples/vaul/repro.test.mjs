// Real-React repros for the bugs in docs/bugs-found/vaul.md.
// vaul 1.1.2 from npm (the v1.1.2 tag), React from node_modules (npm run react:18 | react:19).
// The bug tests fail on purpose: each asserts what should happen. The controls pass.
import assert from 'node:assert/strict';
import test, { mock } from 'node:test';
import { JSDOM } from 'jsdom';

// A Safari user agent: vaul's body position lock only runs there (src/browser.ts isSafari).
const SAFARI = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15';
const { window } = new JSDOM('<!doctype html><body></body>', { userAgent: SAFARI, pretendToBeVisual: true });
window.matchMedia = () => ({ matches: false, addListener() {}, removeListener() {}, addEventListener() {}, removeEventListener() {} });
window.scrollTo = () => {};
Object.defineProperty(window.navigator, 'userAgent', { value: SAFARI });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node,
  getComputedStyle: window.getComputedStyle.bind(window),
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
  MutationObserver: window.MutationObserver, EventTarget: window.EventTarget, ShadowRoot: window.ShadowRoot, DocumentFragment: window.DocumentFragment, KeyboardEvent: window.KeyboardEvent,
  CustomEvent: window.CustomEvent, Event: window.Event,
});
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const { Drawer } = await import('vaul');
const { createElement: h, act, StrictMode, useState } = React;
console.log('react', React.version, 'vaul 1.1.2');

const origError = console.error;
console.error = (...a) => { if (!/not wrapped in act|Missing `Description`|DialogContent/.test(String(a[0]))) origError(...a); };

const key = (k) => act(() => { document.dispatchEvent(new window.KeyboardEvent('keydown', { key: k, bubbles: true })); });
const click = (el) => act(() => { el.dispatchEvent(new window.MouseEvent('click', { bubbles: true })); });
const tick = (ms) => act(async () => { mock.timers.tick(ms); });
const $ = (sel) => document.querySelector(sel);
const body = () => document.body.style;

for (const strict of [false, true]) {
  const tag = `strict=${strict}`;
  let root, container;
  const mount = async (el) => {
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    await act(() => root.render(strict ? h(StrictMode, null, el) : el));
  };
  const unmount = async () => { await act(() => root.unmount()); container.remove(); };
  const setup = () => { mock.timers.reset(); mock.timers.enable({ apis: ['setTimeout', 'setInterval'] }); document.body.removeAttribute('style'); };
  const teardown = async () => { await unmount(); mock.timers.reset(); document.body.removeAttribute('style'); document.body.innerHTML = ''; };

  const Body = ({ title = 'd' }) => h(Drawer.Portal, null,
    h(Drawer.Overlay), h(Drawer.Content, { 'data-testid': title }, h(Drawer.Title, null, title), h(Drawer.Description, null, 'x'), h(Drawer.Close, { id: 'close-' + title }, 'close')));

  // Bug 1, DrawerRoot.tla (EveryCloseAnnounced): onAnimationEnd is not called when the app changes `open`.
  for (const how of ['control: closed by Escape', 'closed by the open prop']) {
    test(`${tag}: onAnimationEnd after close, ${how}`, async () => {
      setup();
      const ends = [];
      let setOpen;
      const App = () => {
        const [open, o] = useState(false); setOpen = o;
        return h(Drawer.Root, { open, onOpenChange: o, onAnimationEnd: (v) => ends.push(v) },
          h(Drawer.Trigger, { id: 'trig' }, 'open'), h(Body));
      };
      await mount(h(App));
      await click($('#trig'));
      assert.ok($('[data-testid=d]'), 'open');
      if (how.startsWith('control')) await key('Escape'); else await act(() => setOpen(false));
      assert.equal($('[data-testid=d]'), null, 'closed');
      await tick(1000);
      await teardown();
      assert.ok(ends.includes(false), `onAnimationEnd calls: ${JSON.stringify(ends)}`);
    });
  }

  // Bug 2, DrawerRoot.tla (LockedWhileOpen): a drawer opened by the open prop, or defaultOpen, never locks the body.
  for (const how of ['control: opened by Trigger', 'opened by the open prop', 'opened by defaultOpen']) {
    test(`${tag}: body position lock while open, ${how}`, async () => {
      setup();
      let setOpen;
      const App = () => {
        const [open, o] = useState(false); setOpen = o;
        if (how.endsWith('defaultOpen')) return h(Drawer.Root, { defaultOpen: true }, h(Body));
        return h(Drawer.Root, { open, onOpenChange: o }, h(Drawer.Trigger, { id: 'trig' }, 'open'), h(Body));
      };
      await mount(h(App));
      if (how.includes('Trigger')) await click($('#trig')); else if (how.includes('prop')) await act(() => setOpen(true));
      await tick(1);
      assert.ok($('[data-testid=d]'), 'open');
      const position = body().position; 
      await teardown();
      assert.equal(position, 'fixed', `body.style.position is ${JSON.stringify(position)} while the drawer is open`);
    });
  }

  // Bug 3, DrawerRoot.tla (ParentRestored): a nested drawer closed by its open prop leaves the parent scaled down.
  for (const how of ['control: closed by Escape', 'closed by the open prop']) {
    test(`${tag}: parent after the nested drawer closes, ${how}`, async () => {
      setup();
      let setNested;
      const App = () => {
        const [nested, n] = useState(false); setNested = n;
        return h(Drawer.Root, { defaultOpen: true },
          h(Drawer.Portal, null, h(Drawer.Overlay), h(Drawer.Content, { 'data-testid': 'parent' },
            h(Drawer.Title, null, 'p'), h(Drawer.Description, null, 'x'),
            h(Drawer.NestedRoot, { open: nested, onOpenChange: n },
              h(Drawer.Trigger, { id: 'ntrig' }, 'nested'), h(Body, { title: 'n' })))));
    };
      await mount(h(App));
      await click($('#ntrig'));
      assert.ok($('[data-testid=n]'), 'nested open');
      const scaled = $('[data-testid=parent]').style.transform;
      assert.match(scaled, /scale\(0\.\d+\)/, 'parent is scaled while the nested drawer is open');
      if (how.startsWith('control')) await key('Escape'); else await act(() => setNested(false));
      assert.equal($('[data-testid=n]'), null, 'nested closed');
      await tick(1);
      const after = $('[data-testid=parent]')?.style.transform;
      await teardown();
      assert.match(after, /scale\(1\)/, `parent transform after the nested drawer closed: ${after}`);
    });
  }

  // Bug 3, DrawerRoot.tla (ParentScaled): a nested drawer opened by its open prop does not scale the parent.
  for (const how of ['control: opened by Trigger', 'opened by the open prop']) {
    test(`${tag}: parent while the nested drawer is open, ${how}`, async () => {
      setup();
      let setNested;
      const App = () => {
        const [nested, n] = useState(false); setNested = n;
        return h(Drawer.Root, { defaultOpen: true },
          h(Drawer.Portal, null, h(Drawer.Overlay), h(Drawer.Content, { 'data-testid': 'parent' },
            h(Drawer.Title, null, 'p'), h(Drawer.Description, null, 'x'),
            h(Drawer.NestedRoot, { open: nested, onOpenChange: n }, h(Drawer.Trigger, { id: 'ntrig' }, 'nested'), h(Body, { title: 'n' })))));
      };
      await mount(h(App));
      if (how.startsWith('control')) await click($('#ntrig')); else await act(() => setNested(true));
      await tick(1);
      assert.ok($('[data-testid=n]'), 'nested open');
      const t = $('[data-testid=parent]').style.transform;
      await teardown();
      assert.match(t, /scale\(0\.\d+\)/, `parent transform while the nested drawer is open: ${JSON.stringify(t)}`);
    });
  }

  // Bug 3, ParentRestored: a nested drawer that unmounts while open never restores its parent.
  test(`${tag}: parent after the nested drawer unmounted while open`, async () => {
    setup();
    let setShow;
    const App = () => {
      const [show, s] = useState(true); setShow = s;
      return h(Drawer.Root, { defaultOpen: true },
        h(Drawer.Portal, null, h(Drawer.Overlay), h(Drawer.Content, { 'data-testid': 'parent' },
          h(Drawer.Title, null, 'p'), h(Drawer.Description, null, 'x'),
          show ? h(Drawer.NestedRoot, null, h(Drawer.Trigger, { id: 'ntrig' }, 'nested'), h(Body, { title: 'n' })) : null)));
    };
    await mount(h(App));
    await click($('#ntrig'));
    await tick(1);
    assert.match($('[data-testid=parent]').style.transform, /scale\(0\.\d+\)/, 'parent is scaled while the nested drawer is open');
    await act(() => setShow(false));
    await tick(1);
    const after = $('[data-testid=parent]')?.style.transform;
    await teardown();
    assert.match(after, /scale\(1\)/, `parent transform after the nested drawer unmounted: ${after}`);
  });

  // Bug 4, DrawerRoot.tla (NoResetWhileOpen): the reset timer of a close fires after the drawer is open again.
  test(`${tag}: snap point is not reset while the drawer was reopened`, async () => {
    setup();
    const calls = [];
    const App = () => {
      const [snap, setSnap] = useState(1);
      return h(Drawer.Root, { snapPoints: [0.5, 1], activeSnapPoint: snap,
        setActiveSnapPoint: (s) => { calls.push({ s, open: !!$('[data-testid=d]') }); setSnap(s); } },
        h(Drawer.Trigger, { id: 'trig' }, 'open'), h(Body));
    };
    await mount(h(App));
    await click($('#trig'));
    await key('Escape');           // closeDrawer(true): resets to snapPoints[0] in 500 ms
    await tick(200);
    await click($('#trig'));       // reopened, at snap point 1
    calls.length = 0;
    await tick(400);               // 600 ms after the close
    await teardown();
    assert.deepEqual(calls.filter((c) => c.open), [], `snap point set while the drawer was open: ${JSON.stringify(calls)}`);
  });

  // Bug 5, DrawerRoot.tla (NoCallbackAfterUnmount): timers call the app's callbacks after unmount.
  test(`${tag}: no app callback after the drawer unmounted`, async () => {
    setup();
    const late = [];
    let mounted = true;
    const App = ({ show }) => show
      ? h(Drawer.Root, { snapPoints: [0.5, 1],
          onAnimationEnd: (v) => late.push('onAnimationEnd(' + v + ')'),
          setActiveSnapPoint: (s) => { if (!mounted) late.push('setActiveSnapPoint(' + s + ')'); } },
        h(Drawer.Trigger, { id: 'trig' }, 'open'), h(Body))
      : null;
    await mount(h(App, { show: true }));
    await click($('#trig'));
    await key('Escape');
    mounted = false;
    await act(() => root.render(strict ? h(StrictMode, null, h(App, { show: false })) : h(App, { show: false })));
    late.length = 0;
    await tick(1000);
    await teardown();
    assert.deepEqual(late, [], `after unmount: ${late.join(', ')}`);
  });

  // Bug 6, DrawerRoot.tla (LockedWhileOpen with Drawers=2): two drawers share one module-level previousBodyPosition.
  for (const how of ['control: A closes after B', 'A closes while B is open']) {
    test(`${tag}: body position lock with two drawers, ${how}`, async () => {
      setup();
      const App = () => h('div', null,
        h(Drawer.Root, null, h(Drawer.Trigger, { id: 'ta' }, 'A'), h(Body, { title: 'a' })),
        h(Drawer.Root, null, h(Drawer.Trigger, { id: 'tb' }, 'B'), h(Body, { title: 'b' })));
      await mount(h(App));
      await click($('#ta'));
      await tick(1);
      await click($('#tb'));   // programmatic open of B while A is open: both modal
      await tick(1);
      const both = body().position;
      if (how.startsWith('control')) { await click($('#close-b')); await tick(1000); await click($('#close-a')); }
      else await click($('#close-a'));
      await tick(1000);
      const stillOpen = how.startsWith('control') ? null : $('[data-testid=b]');
      const position = body().position; 
      await teardown();
      assert.equal(both, 'fixed');
      if (stillOpen) assert.equal(position, 'fixed', `A closed, B open, body.style.position is ${JSON.stringify(position)}`);
      else assert.equal(position, '', 'both closed, body restored');
    });
  }
}

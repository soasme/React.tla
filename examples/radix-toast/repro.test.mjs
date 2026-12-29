// Real-React repros for the bugs in docs/bugs-found/radix-toast.md.
// @radix-ui/react-toast 1.3.8 from npm, React from node_modules (npm run react:18 | react:19), jsdom.
// The bug tests fail on purpose: each asserts what should happen. The controls pass.
// Time is Node's mock timers: setTimeout and Date. The Date of a test is the Date of the library.
import assert from 'node:assert/strict';
import test, { mock } from 'node:test';
import { JSDOM } from 'jsdom';

const { window } = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true, url: 'http://localhost/' });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node,
  getComputedStyle: window.getComputedStyle.bind(window),
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
  MutationObserver: window.MutationObserver, EventTarget: window.EventTarget, ShadowRoot: window.ShadowRoot,
  DocumentFragment: window.DocumentFragment, KeyboardEvent: window.KeyboardEvent,
  CustomEvent: window.CustomEvent, Event: window.Event,
});
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
const React = await import('react');
const { createRoot } = await import('react-dom/client');
const Toast = await import('@radix-ui/react-toast');
const { createElement: h, act, StrictMode, useState } = React;
console.log('react', React.version, '@radix-ui/react-toast 1.3.8');

const origError = console.error;
console.error = (...a) => { if (!/not wrapped in act/.test(String(a[0]))) origError(...a); };

const DURATION = 5000;
const $ = (s) => document.querySelector(s);
const isOpen = () => !!$('li[data-state=open]');
const wrapper = () => $('[role=region]');
const viewportEl = () => $('[role=region] > ol');
const toastEl = () => $('li[data-state]');
const dispatch = (el, ev) => act(() => { el.dispatchEvent(ev); });
const pointerMove = () => dispatch(toastEl(), new window.Event('pointermove', { bubbles: true }));
const pointerLeave = () => dispatch(wrapper(), new window.Event('pointerleave'));
const winBlur = () => dispatch(window, new window.Event('blur'));
const winFocus = () => dispatch(window, new window.Event('focus'));
const focusToast = () => act(() => { toastEl().focus(); });
const blurToast = () => act(() => { toastEl().blur(); });
const advance = (ms) => act(async () => { mock.timers.tick(ms); });

for (const strict of [false, true]) {
  const tag = `strict=${strict}`;
  let root, container;
  const setup = () => {
    mock.timers.reset();
    mock.timers.enable({ apis: ['setTimeout', 'Date'], now: 1_000_000 });
    // the library calls window.setTimeout: let it reach the mock
    window.setTimeout = (...a) => setTimeout(...a);
    window.clearTimeout = (...a) => clearTimeout(...a);
  };
  const mount = async (el) => {
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    await act(() => root.render(strict ? h(StrictMode, null, el) : el));
  };
  const teardown = async () => {
    await act(() => root.unmount()); container.remove(); mock.timers.reset();
    window.dispatchEvent(new window.Event('focus')); document.body.innerHTML = '';
  };

  // Provider, Root and Viewport, as in the Radix docs. `calls` records onOpenChange.
  const Page = ({ calls = [], viewport = true, vpKey, show = true, rootProps = {} }) =>
    h(Toast.Provider, { duration: DURATION },
      show ? h(Toast.Root, { onOpenChange: (o) => calls.push(o), ...rootProps }, h(Toast.Title, null, 'Saved')) : null,
      viewport ? h(Toast.Viewport, { key: vpKey }) : null);

  test(`${tag}: control: an untouched toast closes after its duration`, async () => {
    setup(); const calls = [];
    await mount(h(Page, { calls }));
    assert.ok(isOpen());
    await advance(DURATION - 1); assert.ok(isOpen());
    await advance(1); assert.ok(!isOpen());
    assert.deepEqual(calls, [false]);
    await teardown();
  });

  // Bug 1, RadixToast.tla (NotStuck, Hover): a pause when the whole duration has passed leaves
  // `remaining` at 0, and startTimer(0) starts nothing.
  for (const how of ['control: the pause comes 1 ms late', 'the pause comes in the ms the timer is due']) {
    test(`${tag}: pause at the end of the duration, ${how}`, async () => {
      setup(); const calls = [];
      await mount(h(Page, { calls }));
      await advance(DURATION - 2);
      // the input event is handled before the timer callback of the same millisecond
      mock.timers.setTime(Date.now() + (how.startsWith('control') ? 3 : 2));
      await pointerMove(); await pointerLeave();
      await advance(60_000);
      const open = isOpen();
      await teardown();
      assert.ok(!open, `still open 60 s after the pointer left; onOpenChange calls: ${JSON.stringify(calls)}`);
    });
  }

  // Bug 2, RadixToast.tla (NotRunningWhileHeld, Hover+Focus, Hover+Blur, Focus+Blur): one flag for
  // three pause sources. The first source to end resumes the timer, whatever the others do.
  const holds = {
    'pointer over, focus in then out': async () => { await pointerMove(); await focusToast(); await blurToast(); },
    'pointer over, window blur then focus': async () => { await pointerMove(); await winBlur(); await winFocus(); },
    'focus in, window blur then focus': async () => { await focusToast(); await winBlur(); await winFocus(); },
  };
  for (const [name, f] of Object.entries(holds)) {
    test(`${tag}: ${name}, the toast stays while it is still held`, async () => {
      setup();
      await mount(h(Page));
      await f();
      await advance(DURATION + 100);
      const open = isOpen();
      await teardown();
      assert.ok(open, 'the toast closed while the pointer is still over it or the focus is still in it');
    });
  }
  test(`${tag}: control: pointer over, then it leaves: the toast closes after the duration`, async () => {
    setup();
    await mount(h(Page));
    await pointerMove(); await advance(60_000); assert.ok(isOpen());
    await pointerLeave(); await advance(DURATION + 100);
    const open = isOpen(); await teardown(); assert.ok(!open);
  });
  test(`${tag}: control: focus in then out: the toast closes after the duration`, async () => {
    setup();
    await mount(h(Page));
    await focusToast(); await advance(60_000); assert.ok(isOpen());
    await blurToast(); await advance(DURATION + 100);
    const open = isOpen(); await teardown(); assert.ok(!open);
  });

  // Bug 3, RadixToast.tla (NotRunningWhileHeld, Blur+Hide, Focus+Hide): the listeners exist only while a
  // toast does, and nothing reads the window or the focus when the first toast appears.
  const mountLater = async (before) => {
    const ctl = {}; const calls = [];
    const Shell = () => { const [on, setOn] = useState(false); ctl.show = () => setOn(true); return h(Page, { calls, show: on }); };
    await mount(h(Shell));
    await before();
    await act(() => ctl.show());
    assert.ok(isOpen(), 'the toast is open');
    await advance(DURATION + 100);
    const open = isOpen(); const closed = calls.length > 0;
    await teardown();
    return { open, closed };
  };
  test(`${tag}: a toast that appears while the window is blurred stays until the window has focus`, async () => {
    setup();
    const { open } = await mountLater(() => winBlur());
    assert.ok(open, 'the toast closed after its duration while the window has no focus');
  });
  test(`${tag}: a toast that appears while the focus is in the viewport stays`, async () => {
    setup();
    const { open } = await mountLater(() => act(() => { viewportEl().focus(); }));
    assert.ok(open, 'the toast closed after its duration while the focus is in the viewport');
  });
  test(`${tag}: control: window blur after the toast appeared keeps it open`, async () => {
    setup();
    await mount(h(Page));
    await winBlur(); await advance(60_000);
    const open = isOpen(); await teardown(); assert.ok(open);
  });

  // Bug 4, RadixToast.tla (NotStuck, Hover+Remount, Fix = {"zero"}): isClosePausedRef lives in the Provider,
  // and a new Viewport does not know the toasts were paused.
  for (const how of ['control: pointer never over', 'pointer over, then the Viewport remounts']) {
    test(`${tag}: remount of the Viewport, ${how}`, async () => {
      setup();
      let setKey;
      const Shell = () => { const [k, s] = useState(1); setKey = s; return h(Page, { vpKey: k }); };
      await mount(h(Shell));
      await advance(1000);
      if (!how.startsWith('control')) await pointerMove();
      await act(() => setKey(2));
      await advance(60_000);
      const open = isOpen(); await teardown();
      assert.ok(!open, 'the toast is still open 60 s later, and nothing is holding it');
    });
  }

  // Bug 5, RadixToast.tla (NoEarlyClose, LateViewport+Remount): the timer starts when ToastImpl mounts,
  // whether or not the Viewport is there for the toast to be seen in.
  test(`${tag}: a toast rendered before its Viewport is shown for its duration once the Viewport is there`, async () => {
    setup(); const calls = [];
    let setVp;
    const Shell = () => { const [v, s] = useState(false); setVp = s; return h(Page, { calls, viewport: v }); };
    await mount(h(Shell));
    await advance(DURATION + 1000);
    await act(() => setVp(true));
    const open = isOpen();
    await teardown();
    assert.ok(open, `the Viewport appeared and the toast was gone; onOpenChange calls: ${JSON.stringify(calls)}`);
  });
  test(`${tag}: a Viewport that is away for the duration takes the toast with it`, async () => {
    setup(); const calls = [];
    let setVp;
    const Shell = () => { const [v, s] = useState(true); setVp = s; return h(Page, { calls, viewport: v }); };
    await mount(h(Shell));
    await advance(1000);
    await act(() => setVp(false));
    await advance(DURATION);
    await act(() => setVp(true));
    const open = isOpen();
    await teardown();
    assert.ok(open, `the toast was closed while no Viewport was there to show it; onOpenChange calls: ${JSON.stringify(calls)}`);
  });

  // Bug 6, RadixToast.tla (EscapeOnce): DismissableLayer and the li's onKeyDown both call onEscapeKeyDown.
  for (const where of ['control: focus outside the toast', 'focus in the toast']) {
    test(`${tag}: Escape, ${where}: onEscapeKeyDown is called once`, async () => {
      setup(); const esc = [];
      await mount(h(Page, { rootProps: { onEscapeKeyDown: () => esc.push(1) } }));
      if (!where.startsWith('control')) await focusToast();
      await dispatch(where.startsWith('control') ? document.body : toastEl(),
                     new window.KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
      const open = isOpen(); await teardown();
      assert.equal(open, false, 'Escape closes the toast');
      assert.equal(esc.length, 1, `onEscapeKeyDown calls: ${esc.length}`);
    });
  }
}

// Real-React repros for the bugs in docs/bugs-found/floating-ui.md.
// @floating-ui/react 0.27.20 from npm (tag @floating-ui/react@0.27.20), React from node_modules
// (npm run react:18 | react:19). The bug tests fail on purpose: each asserts what should happen.
// The controls pass.
import './setup.mjs';
import assert from 'node:assert/strict';
import test, { mock } from 'node:test';

const React = await import('react');
const { createRoot } = await import('react-dom/client');
const F = await import('@floating-ui/react');
const { createElement: h, act, StrictMode, useState, Fragment } = React;
console.log('react', React.version, '@floating-ui/react 0.27.20');

// jsdom has no layout. The reference is at (100,100)-(150,120), the floating element
// under it, wider, at (100,130)-(200,180): safePolygon reads these.
const RECTS = {
  ref: { left: 100, top: 100, right: 150, bottom: 120, width: 50, height: 20, x: 100, y: 100 },
  flt: { left: 100, top: 130, right: 200, bottom: 180, width: 100, height: 50, x: 100, y: 130 },
};
window.HTMLElement.prototype.getBoundingClientRect = function () {
  return RECTS[this.id] ?? { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0, x: 0, y: 0 };
};
// Points: inside the reference, in the gap that is inside the polygon (a 40 ms wait), far away.
const IN_REF = [120, 119], IN_POLYGON = [170, 130.2], AWAY = [500, 500];

// onOpenChange calls, and the mousemove listeners on the document that are live.
let calls = [], live = new Set();
const addL = document.addEventListener.bind(document), remL = document.removeEventListener.bind(document);
document.addEventListener = (t, f, o) => { if (t === 'mousemove') live.add(f); return addL(t, f, o); };
document.removeEventListener = (t, f, o) => { if (t === 'mousemove') live.delete(f); return remL(t, f, o); };

let setSwap;
function Tip({ delay = 0, safe = false, focus = false }) {
  const [open, setOpen] = useState(false);
  const [gen, setGen] = useState(0);
  setSwap = () => setGen((g) => g + 1);
  const { refs, context } = F.useFloating({
    open,
    onOpenChange: (o, _e, reason) => { calls.push([o, reason]); setOpen(o); },
  });
  const hover = F.useHover(context, { delay, handleClose: safe ? F.safePolygon() : null });
  const foc = F.useFocus(context, { enabled: focus, visibleOnly: false });
  const dismiss = F.useDismiss(context);
  const { getReferenceProps, getFloatingProps } = F.useInteractions([hover, foc, dismiss]);
  Tip.close = () => setOpen(false);          // the app closes it itself (a button inside, a route change)
  return h(Fragment, null,
    h('button', { key: gen, id: 'ref', ref: refs.setReference, ...getReferenceProps() }, 'ref'),
    open && h('div', { id: 'flt', ref: refs.setFloating, ...getFloatingProps() }, 'tip'));
}

const ref = () => document.getElementById('ref');
const isOpen = () => !!document.getElementById('flt');
const fire = (el, type, [x, y] = [0, 0]) => act(() => {
  el.dispatchEvent(new window.MouseEvent(type, { bubbles: type !== 'mouseenter' && type !== 'mouseleave', clientX: x, clientY: y }));
});
const tick = (ms) => act(async () => { mock.timers.tick(ms); });

for (const strict of [false, true]) {
  const tag = `strict=${strict}`;
  let root, container;
  const mount = async (props) => {
    calls = []; live.clear();
    mock.timers.reset(); mock.timers.enable({ apis: ['setTimeout'] });
    container = document.createElement('div');
    document.body.appendChild(container);
    root = createRoot(container);
    const el = h(Tip, props);
    await act(() => root.render(strict ? h(StrictMode, null, el) : el));
  };
  const unmount = async () => { await act(() => root.unmount()); container.remove(); };
  const cleanup = async () => { if (root) { const r = root; root = null; await act(() => r.unmount()); container.remove(); } mock.timers.reset(); };
  const scenario = (name, props, body) => test(name, async () => { await mount(props); try { await body(); } finally { await cleanup(); } });

  // Bug 1, Hover.tla (NoStuckOpen): the reference element is replaced while the popover is open and
  // the hook waits to close it. The cleanup of the effect on `elements.domReference` drops the timer.
  for (const [what, swap] of [['control: the reference stays', false], ['the reference is replaced', true]]) {
    scenario(`${tag}: close delay, ${what}`, { delay: { close: 300 } }, async () => {
      await fire(ref(), 'mouseenter');
      assert.equal(isOpen(), true);
      await fire(ref(), 'mouseleave', AWAY);          // the close timer starts
      if (swap) await act(async () => setSwap());      // within the delay
      await tick(1000);
      assert.equal(isOpen(), false, 'the pointer is away and the popover is still open');
    });
    scenario(`${tag}: safePolygon, ${what}`, { safe: true }, async () => {
      await fire(ref(), 'mouseenter');
      assert.equal(isOpen(), true);
      await fire(ref(), 'mouseleave', IN_REF);        // the mousemove handler is bound
      await fire(document.body, 'mousemove', [125, 125]);   // the pointer rests in the gap: stay
      if (swap) await act(async () => setSwap());
      await fire(document.body, 'mousemove', AWAY);
      await tick(1000);
      assert.equal(isOpen(), false, 'the pointer is away and the popover is still open');
    });
  }

  // Bug 3, Hover.tla (NoHandlerWhenClosed): the pointer passes over the reference, the popover is
  // not opened (delay.open), and mouseleave binds the safePolygon handler on the document anyway.
  for (const [what, pass] of [['control: nothing hovered', false], ['pointer passes over the reference', true]]) {
    scenario(`${tag}: closed popover, ${what}`, { delay: { open: 500 }, safe: true }, async () => {
      if (pass) {
        await fire(ref(), 'mouseenter');
        await tick(100);
        await fire(ref(), 'mouseleave', IN_REF);
        await tick(1000);
      }
      assert.equal(isOpen(), false);
      assert.equal(live.size, 0, `${live.size} mousemove listener on the document while closed`);
    });
  }

  // Bug 4a, Hover.tla (NoCallbackAfterUnmount): the 40 ms timer of safePolygon outlives the component.
  for (const [what, doUnmount] of [['control: stays mounted', false], ['unmounted within 40 ms', true]]) {
    scenario(`${tag}: safePolygon timer, ${what}`, { safe: true }, async () => {
      await fire(ref(), 'mouseenter');
      await fire(ref(), 'mouseleave', IN_REF);
      await fire(document.body, 'mousemove', IN_POLYGON);   // the pointer is in the polygon: wait 40 ms, then close
      calls = [];
      if (doUnmount) { await unmount(); root = null; }
      await tick(100);
      if (doUnmount) assert.deepEqual(calls, [], 'onOpenChange was called after the unmount');
      else assert.deepEqual(calls, [[false, 'safe-polygon']]);   // the timer is meant to close it
    });
  }

  // Bug 4b, Hover.tla (NoCloseUnderPointer): the 40 ms timer is not cancelled when the popover closes.
  // Leaving the reference inside the polygon starts it; a mousemove that stays inside clears it.
  for (const [what, wait] of [['control: a mousemove cleared the timer', false], ['timer pending when it closed', true]]) {
    scenario(`${tag}: safePolygon timer, ${what}, popover reopened`, { safe: true }, async () => {
      await fire(ref(), 'mouseenter');
      await fire(ref(), 'mouseleave', IN_REF);
      if (!wait) await fire(document.body, 'mousemove', [125, 125]);   // still between the two: stay
      await act(async () => Tip.close());                // closed by the app
      assert.equal(isOpen(), false);
      await fire(ref(), 'mouseenter');                   // the pointer is back on the reference: open
      assert.equal(isOpen(), true);
      await tick(100);
      assert.equal(isOpen(), true, 'closed by the old timer, with the pointer on the reference: ' + JSON.stringify(calls));
    });
  }

  // Bug 2, Hover.tla (NoStuckOpen): the pointer enters the reference (the open timer starts), something else
  // opens the popover, the pointer leaves while it is open (leave does not clear the timer then), the app
  // closes the popover itself. The timer opens it again with the pointer away.
  for (const [what, appCloses] of [['control: closed by the hook', false], ['the app closes it', true]]) {
    scenario(`${tag}: open timer, ${what}`, { delay: { open: 500 }, safe: true, focus: true }, async () => {
      await fire(ref(), 'mouseenter');                        // the open timer: 500 ms
      await tick(100);
      await act(() => ref().focus());                          // open by focus
      assert.equal(isOpen(), true);
      await fire(ref(), 'mouseleave', IN_REF);                 // open: the timer is not cleared
      await fire(document.body, 'mousemove', [125, 125]);      // still between the two: stay
      if (appCloses) await act(async () => Tip.close());       // a button inside, a route change
      else await act(() => ref().blur());                      // control: closed through onOpenChange, which clears the timer
      await fire(document.body, 'mousemove', AWAY);
      await tick(1000);
      assert.equal(isOpen(), false, 'opened by the timer of a hover that is over: ' + JSON.stringify(calls));
    });
  }

  // Bug 5, Hover.tla (NoCallbackAfterUnmount, useFocus): onBlur keeps only the last of its timers.
  for (const [what, twice] of [['control: one blur', false], ['two blurs', true]]) {
    scenario(`${tag}: useFocus blur timer, ${what}, unmounted`, { focus: true }, async () => {
      await act(() => ref().focus());
      assert.equal(isOpen(), true);
      await act(() => ref().blur());
      if (twice) { await act(() => ref().focus()); await act(() => ref().blur()); }
      calls = [];
      await unmount(); root = null;
      await tick(100);
      assert.deepEqual(calls, [], 'onOpenChange was called after the unmount');
    });
  }
}

// Bug 6, Position.tla (PositionIsCurrent, Async = TRUE): useFloating writes the result of every
// computePosition call, in the order the results come. With a custom `platform` whose measurement is
// asynchronous the result for the old reference can come last.
{
  const { platform: domPlatform, autoUpdate } = await import('@floating-ui/dom');
  const { useFloating } = await import('@floating-ui/react-dom');
  RECTS.refA = { left: 100, top: 100, right: 150, bottom: 120, width: 50, height: 20, x: 100, y: 100 };
  RECTS.refB = { left: 300, top: 100, right: 350, bottom: 120, width: 50, height: 20, x: 300, y: 100 };
  RECTS.pop = { left: 0, top: 0, right: 0, bottom: 0, width: 0, height: 0, x: 0, y: 0 };

  for (const strict of [false, true]) {
    const tag = `strict=${strict}`;
    for (const [what, order] of [['control: answers in order', 'in order'], ['answers out of order', 'reversed']]) {
      test(`${tag}: position after the reference was replaced, ${what}`, async () => {
        const pending = [];     // each call of getElementRects waits here until the test answers it
        const platform = {
          ...domPlatform,
          getElementRects: (data) => new Promise((resolve) => pending.push(() => resolve(domPlatform.getElementRects(data)))),
        };
        let setGen;
        function Pop() {
          const [gen, sg] = useState(0);
          setGen = sg;
          const { refs, floatingStyles } = useFloating({ open: true, platform, whileElementsMounted: autoUpdate });
          return h(Fragment, null,
            h('button', { key: gen, id: gen % 2 ? 'refB' : 'refA', ref: refs.setReference }, 'ref'),
            h('div', { id: 'pop', ref: refs.setFloating, style: floatingStyles }, 'pop'));
        }
        const container = document.createElement('div');
        document.body.appendChild(container);
        const root = createRoot(container);
        const answer = (n) => act(async () => { pending.splice(0, n).forEach((f) => f()); await new Promise((r) => setTimeout(r, 0)); });
        try {
          await act(() => root.render(strict ? h(StrictMode, null, h(Pop)) : h(Pop)));
          const first = pending.length;                    // measurements of the first reference, still waiting
          await act(async () => setGen(1));                // the reference is another element, at x = 300
          const second = pending.length - first;
          assert.ok(first > 0 && second > 0, `calls: ${first}, ${second}`);
          const old = pending.splice(0, first), now = pending.splice(0, second);
          const queue = order === 'in order' ? [...old, ...now] : [...now, ...old];
          for (const f of queue) await act(async () => { f(); await new Promise((r) => setTimeout(r, 0)); });
          const x = document.getElementById('pop').style.transform;
          assert.match(x, /translate\(325px/, `positioned for the reference that was removed: ${x}`);
        } finally {
          await act(() => root.unmount());
          container.remove();
        }
      });
    }
  }
}

// Checked, no bug: a FloatingPortal whose `root` changes while mounted moves its node (the third effect of
// useFloatingPortalNode returns early while portalNodeRef is set, but the cleanup of the first effect runs
// when portalNode is set and resets the ref in a microtask), and its node is removed on unmount.
// Not a model: tested directly.
for (const strict of [false, true]) {
  test(`strict=${strict}: FloatingPortal follows a new root and leaves nothing behind`, async () => {
    const a = document.createElement('div'), b = document.createElement('div'), c = document.createElement('div');
    document.body.append(a, b, c);
    let setRoot;
    function App() {
      const [root, sr] = useState(a);
      setRoot = sr;
      return h(F.FloatingPortal, { root }, h('span', { id: 'x' }, 'hi'));
    }
    const r = createRoot(c);
    const settle = () => act(async () => { await Promise.resolve(); });
    await act(() => r.render(strict ? h(StrictMode, null, h(App)) : h(App)));
    await settle();
    assert.equal(a.querySelectorAll('#x').length, 1);
    await act(async () => setRoot(b));
    await settle();
    assert.equal(a.querySelectorAll('#x').length + b.querySelectorAll('#x').length, 1);
    assert.equal(b.querySelectorAll('#x').length, 1, 'the portal did not follow the root');
    await act(() => r.unmount());
    assert.equal(a.children.length + b.children.length, 0, 'a portal node is left in the DOM');
    a.remove(); b.remove(); c.remove();
  });
}

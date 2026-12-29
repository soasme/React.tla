// Random sequences of adding and removing two keyed <CSSTransition> children of a
// <TransitionGroup>, with random enter, exit, appear and StrictMode. At rest the
// group must show the keys it was given, and no node may carry classes but
// enter-done. Run: REPRO_DIR=react-19.3.1 N=300 SEED=1 node fuzz.mjs
// It reports the runs where the keys are wrong (badKeys) and the ones where the
// classes are (badClass, the bugs 1 and 2 of the page).
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
const dir = resolve(dirname(fileURLToPath(import.meta.url)), process.env.REPRO_DIR ?? 'react-19.3.1');
const require = createRequire(dir + '/');
const { JSDOM } = require('jsdom');
const { window } = new JSDOM('<!doctype html><body></body>', { url: 'http://localhost/' });
Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true, Element: window.Element });
console.error = () => {};
const React = require('react');
const { createRoot } = require('react-dom/client');
const { CSSTransition, TransitionGroup } = require('react-transition-group');
const { createElement: h, act, StrictMode } = React;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let seed = +process.env.SEED || 1; const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >> 10) % n; };
const refs = {};
const ref = (k) => (refs[k] ??= { current: null });
let badKeys = 0, badClass = 0;
for (let iter = 0; iter < +(process.env.N||200); iter++) {
  const container = document.createElement('div'); document.body.append(container);
  const root = createRoot(container);
  const opts = { enter: !!rnd(2), exit: !!rnd(2), appear: !!rnd(2), strict: !!rnd(2) };
  let keys = new Set(rnd(2) ? ['a'] : []);
  const render = () => {
    const el = h(TransitionGroup, { appear: opts.appear, enter: opts.enter, exit: opts.exit, component: 'ul' },
      [...keys].sort().map((k) => h(CSSTransition, { key: k, timeout: 20, classNames: 'f', nodeRef: ref(k + iter) }, h('li', { ref: ref(k + iter) }, k))));
    return opts.strict ? h(StrictMode, null, el) : el;
  };
  await act(() => root.render(render()));
  const log = [];
  for (let i = 0; i < 2 + rnd(5); i++) {
    const k = rnd(2) ? 'a' : 'b';
    keys.has(k) ? keys.delete(k) : keys.add(k);
    log.push('toggle ' + k);
    await act(() => root.render(render()));
    const d = rnd(4) * 10; log.push('wait ' + d);
    if (d) await act(() => sleep(d));
  }
  await act(() => sleep(150));
  const lis = [...container.querySelectorAll('li')];
  const got = lis.map((l) => l.textContent + ':' + l.className).sort().join(' ');
  const exp = [...keys].sort().map(k => k).join(',');
  const okKeys = lis.map((l) => l.textContent).sort().join(',') === exp;
  const okClass = lis.every((l) => !/exit|active|enter(?!-done)/.test(l.className.replace(/f-enter-done/g,'')) );
  if (!okKeys) { badKeys++; console.log('KEYS', JSON.stringify(opts), log.join(','), 'expected', exp, 'got', got); }
  if (!okClass) { badClass++; if (badClass <= 2) console.log('CLASS', JSON.stringify(opts), log.join(','), 'expected', exp, 'got', got); }
  await act(() => root.unmount());
}
console.log(`runs ${process.env.N ?? 200}, badKeys ${badKeys}, badClass ${badClass}`);

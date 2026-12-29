// Shared by the repro tests. Loads jsdom, React, @tanstack/react-virtual and Testing Library
// from the node_modules of the directory the test is run in (react-18 or react-19).
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'noop.js'));
const dom = new (require('jsdom').JSDOM)('<!doctype html><html><body></body></html>', {
  url: 'http://localhost/',
  pretendToBeVisual: true,
});
Object.assign(globalThis, {
  window: dom.window, document: dom.window.document,
  IS_REACT_ACT_ENVIRONMENT: true,
});
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });
export const React = require('react');
export const { render, act, cleanup } = require('@testing-library/react');
export const rv = require('@tanstack/react-virtual');
export const reactVersion = require('react/package.json').version;
export const rvVersion = require('@tanstack/react-virtual/package.json').version;

// jsdom has no layout. A scroll element is 100px high, an item is as high as the test says,
// and scrollTop and scrollTo work on a plain number, clamped to the content, like a browser.
export function fakeScroller(el, { height = 100 } = {}) {
  let top = 0;
  let content = 0;
  Object.defineProperty(el, 'clientHeight', { get: () => height, configurable: true });
  Object.defineProperty(el, 'clientWidth', { get: () => 300, configurable: true });
  Object.defineProperty(el, 'scrollHeight', { get: () => content, configurable: true });
  Object.defineProperty(el, 'scrollTop', {
    get: () => top,
    set: (v) => { top = Math.max(0, Math.min(v, Math.max(content - height, 0))); },
    configurable: true,
  });
  el.scrollTo = ({ top: t }) => {
    if (t === undefined) return;
    const before = top;
    el.scrollTop = t;
    // a browser reports the scroll in a later task, not inside the call
    if (top !== before) setTimeout(() => el.dispatchEvent(new window.Event('scroll')), 0);
  };
  return {
    setContent: (h) => { content = h; },
    // the user scrolls: a scroll event after the position changed
    userScroll: (t) => { el.scrollTop = t; el.dispatchEvent(new window.Event('scroll')); },
  };
}

// A ResizeObserver the test drives by hand.
export function fakeResizeObserver() {
  const observers = new Set();
  class RO {
    constructor(cb) { this.cb = cb; this.targets = new Set(); observers.add(this); }
    observe(t) { this.targets.add(t); }
    unobserve(t) { this.targets.delete(t); }
    disconnect() { this.targets.clear(); observers.delete(this); }
  }
  window.ResizeObserver = RO;
  globalThis.ResizeObserver = RO;
  return {
    observers,
    targets: () => [...observers].flatMap((o) => [...o.targets]),
    // deliver sizes: entries is [[element, blockSize], ...]
    deliver: (entries) => {
      for (const o of [...observers]) {
        const mine = entries.filter(([el]) => o.targets.has(el));
        if (mine.length) {
          o.cb(mine.map(([target, size]) => ({
            target, borderBoxSize: [{ blockSize: size, inlineSize: 300 }],
            contentRect: { width: 300, height: size },
          })), o);
        }
      }
    },
  };
}

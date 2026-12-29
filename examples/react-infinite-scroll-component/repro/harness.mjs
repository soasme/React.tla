// Shared by the repro tests. Loads jsdom, React, Testing Library and
// react-infinite-scroll-component from the node_modules of the directory the test
// is run in (react-18 or react-19), and provides an IntersectionObserver that
// follows the specification's rules: an entry is queued only when the value for
// a target differs from the one the observer last computed (the first
// computation always queues one), and entries are delivered in a later task,
// all that are queued at once.
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'noop.js'));
const dom = new (require('jsdom').JSDOM)('<!doctype html><html><body></body></html>', { url: 'http://localhost/', pretendToBeVisual: true });
const w = dom.window;
Object.assign(globalThis, {
  window: w, document: w.document, HTMLElement: w.HTMLElement, MouseEvent: w.MouseEvent,
  TouchEvent: w.TouchEvent ?? class TouchEvent extends w.Event {}, Event: w.Event,
  requestAnimationFrame: (f) => setTimeout(f, 0),
  IS_REACT_ACT_ENVIRONMENT: true,
});
Object.defineProperty(globalThis, 'navigator', { value: w.navigator, configurable: true });

// jsdom has no layout: the "Pull down" content is 100 px high, so a pull can go to 150 px.
w.HTMLElement.prototype.getBoundingClientRect = function () {
  const hgt = this.tagName === 'H3' || this.style.position === 'absolute' ? 100 : 0;
  return { x: 0, y: 0, top: 0, left: 0, right: 0, bottom: hgt, width: 0, height: hgt };
};
// Work that takes long enough for React's scheduler to yield (it yields after 5 ms).
export const busy = (ms) => { const t = Date.now(); while (Date.now() - t < ms); };

export const React = require('react');
export const { render, act, cleanup, screen } = require('@testing-library/react');
export const InfiniteScroll = require('react-infinite-scroll-component').default;
export const { useInfiniteScroll } = require('react-infinite-scroll-component');
export const reactVersion = require('react/package.json').version;
export const libVersion = require('node:fs').readFileSync(join(process.cwd(), 'node_modules/react-infinite-scroll-component/package.json'), 'utf8').match(/"version": "([^"]+)"/)[1];
export { dom };

// --- IntersectionObserver as the specification has it -----------------------
const instances = new Set();
const visible = new WeakMap();           // element -> boolean, what the page shows

class MockIntersectionObserver {
  constructor(callback, options = {}) {
    this.callback = callback;
    this.options = options;
    this.targets = new Map();            // target -> last computed value (undefined: none yet)
    this.queue = [];                     // entries computed, not delivered
    this.disconnected = false;
    instances.add(this);
  }
  observe(target) { if (!this.targets.has(target)) this.targets.set(target, undefined); }
  unobserve(target) { this.targets.delete(target); }
  // An assumption (not established in Chromium): entries not yet delivered are dropped by disconnect().
  disconnect() { this.targets.clear(); this.queue = []; this.disconnected = true; }
  takeRecords() { const q = this.queue; this.queue = []; return q; }
}
globalThis.IntersectionObserver = MockIntersectionObserver;
w.IntersectionObserver = MockIntersectionObserver;

const entryFor = (target, isIntersecting) => ({
  target, isIntersecting, intersectionRatio: isIntersecting ? 1 : 0,
  time: 0, boundingClientRect: {}, intersectionRect: {}, rootBounds: null,
});

// The page scrolls: the element is in view, or it is not.
export function setVisible(element, value) { visible.set(element, value); }
// The browser renders: each observer queues an entry for each target whose value changed.
export function computeNow() {
  for (const io of instances) {
    for (const [target, last] of io.targets) {
      const now = !!visible.get(target);
      if (now !== last) { io.targets.set(target, now); io.queue.push(entryFor(target, now)); }
    }
  }
}
// The browser's notify task: each observer gets what it has queued, in one call.
export function notifyNow() {
  for (const io of [...instances]) {
    if (!io.queue.length) continue;
    const entries = io.queue; io.queue = [];
    io.callback(entries, io);
  }
}
export const deliver = () => act(async () => { computeNow(); notifyNow(); });
export const liveObservers = () => [...instances].filter((io) => !io.disconnected);
export const resetObservers = () => instances.clear();
export const tick = (ms = 0) => new Promise((r) => setTimeout(r, ms));

// Shared by the repro tests. Loads jsdom, React, Testing Library and
// react-intersection-observer from the node_modules of the directory the test
// is run in (react-18 or react-19), and provides an IntersectionObserver that
// follows the specification's observe/unobserve/queue rules and delivers
// entries only when the test says so.
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'noop.js'));
const dom = new (require('jsdom').JSDOM)('<!doctype html><html><body></body></html>', { url: 'http://localhost/' });
Object.assign(globalThis, {
  window: dom.window, document: dom.window.document,
  IS_REACT_ACT_ENVIRONMENT: true,
});
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });

export const React = require('react');
export const { render, act, cleanup } = require('@testing-library/react');
export const lib = require('react-intersection-observer');
export const reactVersion = require('react/package.json').version;
export const libVersion = require('node:fs').readFileSync(join(process.cwd(), 'node_modules/react-intersection-observer/package.json'), 'utf8').match(/"version": "([^"]+)"/)[1];

// --- IntersectionObserver as the specification has it -----------------------
// observe(t) on a target that is already observed does nothing (the observer has
// no new value for it). When the browser renders (deliver()), each observer
// compares what is true for each target with the value it last computed and
// queues an entry if they differ; the first computation always does.
const instances = new Set();
const visible = new WeakMap();           // element -> boolean, what the page shows

class MockIntersectionObserver {
  constructor(callback, options = {}) {
    this.callback = callback;
    this.options = options;
    this.thresholds = [].concat(options.threshold ?? 0);
    this.targets = new Map();            // target -> last computed value (undefined: none yet)
    this.disconnected = false;
    instances.add(this);
  }
  observe(target) {
    if (!this.targets.has(target)) this.targets.set(target, undefined);
  }
  unobserve(target) { this.targets.delete(target); }
  disconnect() { this.targets.clear(); this.disconnected = true; }
  takeRecords() { return []; }
}
globalThis.IntersectionObserver = MockIntersectionObserver;
dom.window.IntersectionObserver = MockIntersectionObserver;

const entryFor = (target, isIntersecting) => ({
  target, isIntersecting, intersectionRatio: isIntersecting ? 1 : 0,
  time: 0, boundingClientRect: {}, intersectionRect: {}, rootBounds: null,
});

// The page scrolls: the element is in view, or it is not.
export function setVisible(element, value) { visible.set(element, value); }
// The browser renders: observers report what changed since they last looked.
export function deliverNow() {
  for (const io of [...instances]) {
    const entries = [];
    for (const [target, last] of io.targets) {
      const now = !!visible.get(target);
      if (now !== last) { io.targets.set(target, now); entries.push(entryFor(target, now)); }
    }
    if (entries.length) io.callback(entries, io);
  }
}
export const deliver = () => act(async () => { deliverNow(); });
export const liveObservers = () => [...instances].filter((io) => !io.disconnected);
export const observedTargets = () => liveObservers().reduce((n, io) => n + io.targets.size, 0);
export const resetObservers = () => instances.clear();

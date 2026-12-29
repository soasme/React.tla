// Shared by the repro tests. Loads jsdom, React, TanStack Query and Testing Library
// from the node_modules of the directory the test is run in (react-18 or react-19).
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
export const tq = require('@tanstack/react-query');
export const reactVersion = require('react/package.json').version;
export const tqVersion = require('@tanstack/react-query/package.json').version;

// A queryFn whose every call waits until the test settles it.
export function network() {
  const requests = [];
  const queryFn = (ctx) => new Promise((resolve, reject) => requests.push({ key: ctx.queryKey, signal: ctx.signal, resolve, reject }));
  return { queryFn, requests };
}
export const tick = (ms = 5) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });

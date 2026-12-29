// Shared by the repro tests. Loads jsdom, React, SWR and Testing Library from
// the node_modules of the directory the test is run in (react-18 or react-19).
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
export const swr = require('swr');
export const useSWR = swr.default;
export const { SWRConfig, useSWRConfig } = swr;
export const reactVersion = require('react/package.json').version;
export const swrVersion = require('swr/package.json').version;

// A fetcher whose every request waits until the test settles it.
export function controlledFetcher() {
  const requests = [];
  const fetcher = (key) => new Promise((resolve, reject) => requests.push({ key, resolve, reject }));
  return { fetcher, requests };
}
export const flush = () => act(async () => { await new Promise((r) => setTimeout(r, 0)); });
export const fresh = () => new Map();

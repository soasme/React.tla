// Shared by the repro tests. Loads jsdom, React, ahooks and Testing Library from
// the node_modules of the directory the test is run in (react-18 or react-19).
import { createRequire } from 'node:module';
import { join } from 'node:path';

const require = createRequire(join(process.cwd(), 'noop.js'));
const dom = new (require('jsdom').JSDOM)('<!doctype html><html><body></body></html>', { url: 'http://localhost/' });
Object.assign(globalThis, { window: dom.window, document: dom.window.document, IS_REACT_ACT_ENVIRONMENT: true });
Object.defineProperty(globalThis, 'navigator', { value: dom.window.navigator, configurable: true });
export const React = require('react');
export const { render, act, cleanup, screen, fireEvent } = require('@testing-library/react');
// AHOOKS_BUNDLE=/path/to/other-build.cjs runs the same tests on another build of ahooks.
const ahooks = require(process.env.AHOOKS_BUNDLE ?? 'ahooks');
export const { useRequest, clearCache } = ahooks;
export const reactVersion = require('react/package.json').version;
export const ahooksVersion = process.env.AHOOKS_BUNDLE ? `bundle ${process.env.AHOOKS_BUNDLE.split('/').pop()}` : require('ahooks/package.json').version;

// A service whose every call waits until the test settles it.
export function controlledService() {
  const calls = [];
  const service = (...args) => new Promise((resolve, reject) => calls.push({ args, resolve, reject }));
  return { service, calls };
}
export const sleep = (ms) => act(async () => { await new Promise((r) => setTimeout(r, ms)); });
export const flush = () => sleep(0);

// jsdom + globals for the repro tests.
import { JSDOM } from 'jsdom';
export const { window } = new JSDOM('<!doctype html><body></body>', { pretendToBeVisual: true, url: 'http://localhost/' });
Object.assign(globalThis, {
  window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true,
  HTMLElement: window.HTMLElement, Element: window.Element, Node: window.Node, SVGElement: window.SVGElement,
  ShadowRoot: window.ShadowRoot, DocumentFragment: window.DocumentFragment,
  getComputedStyle: window.getComputedStyle.bind(window),
  requestAnimationFrame: window.requestAnimationFrame.bind(window),
  cancelAnimationFrame: window.cancelAnimationFrame.bind(window),
  MutationObserver: window.MutationObserver, EventTarget: window.EventTarget,
  KeyboardEvent: window.KeyboardEvent, MouseEvent: window.MouseEvent, Event: window.Event, FocusEvent: window.FocusEvent,
  CustomEvent: window.CustomEvent,
});
Object.defineProperty(globalThis, 'navigator', { value: window.navigator, configurable: true });
// The library calls window.setTimeout; late-bound so that node:test's mock timers see it.
window.setTimeout = (...a) => globalThis.setTimeout(...a);
window.clearTimeout = (...a) => globalThis.clearTimeout(...a);

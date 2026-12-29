// Checks, in the real Chromium that Playwright installs, the rule of the browser's IntersectionObserver that
// harness.mjs imitates, and that bug 4 depends on:
//   observe() on a target the observer already has does nothing (no new entry), while unobserve() then observe() makes a new one.

// Run: NODE_PATH=$(npm root -g) node io-semantics.chromium.mjs   (needs the `playwright` package)
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const browser = await chromium.launch();
const page = await browser.newPage();
await page.setContent('<div id="t" style="height:50px">in view</div>');
const result = await page.evaluate(async () => {
  const t = document.getElementById('t');
  const log = [];
  const io = new IntersectionObserver((entries) => entries.forEach((e) => log.push(['A', e.isIntersecting])));
  io.observe(t);
  await new Promise((r) => setTimeout(r, 200));           // the initial entry
  io.observe(t);                                          // again, after that
  await new Promise((r) => setTimeout(r, 200));
  const afterSecondObserve = log.length;
  io.unobserve(t); io.observe(t);                         // a new registration: a new initial entry
  await new Promise((r) => setTimeout(r, 200));
  return { afterSecondObserve, afterReobserve: log.length };
});
console.log(JSON.stringify(result));
await browser.close();
if (result.afterSecondObserve !== 1 || result.afterReobserve !== 2) process.exit(1);
console.log('ok: observe() on a target already observed gives no new entry; unobserve then observe does');

// Checks, in the Chromium that Playwright installs, the two rules of the browser that
// the repro tests' IntersectionObserver imitates: an observer does not report a target
// again while its value (in view or not) is unchanged, also when content is added above
// it (bug 1). What disconnect() does with entries that are queued and not yet delivered
// is not checked here (the specification does not clear them; the model and the tests
// drop them, see the README).
// Run: NODE_PATH=$(npm root -g) node io-semantics.chromium.mjs
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)('playwright');
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 400, height: 600 } });
await page.setContent('<div id="list"><p style="height:50px;margin:0">item</p></div><div id="s" style="height:1px"></div>');
const result = await page.evaluate(async () => {
  const frames = (n) => new Promise((r) => { const f = (k) => (k ? requestAnimationFrame(() => f(k - 1)) : r()); f(n); });
  const out = {};
  let calls = [];
  const io = new IntersectionObserver((es) => calls.push(es.map((e) => e.isIntersecting)), { rootMargin: '0px 0px 20% 0px' });
  io.observe(document.getElementById('s'));
  await frames(3);
  out.first = JSON.stringify(calls);
  calls = [];
  document.getElementById('list').insertAdjacentHTML('beforeend', '<p style="height:50px;margin:0">more</p>');   // the page is short: the sentinel moves down, is still in view
  await frames(3);
  out.afterShortPage = JSON.stringify(calls);
  calls = [];
  document.getElementById('list').insertAdjacentHTML('beforeend', '<p style="height:2000px;margin:0">long</p>');
  await frames(3);
  out.afterLongPage = JSON.stringify(calls);
  io.disconnect();
  return out;
});
console.log(JSON.stringify(result));
const ok = result.first === '[[true]]' && result.afterShortPage === '[]' && result.afterLongPage === '[[false]]';
console.log(ok ? 'ok' : 'UNEXPECTED');
await browser.close();
process.exit(ok ? 0 : 1);

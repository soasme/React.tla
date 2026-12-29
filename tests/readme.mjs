// Does what README.md tells a user to do, and checks that it gives what the
// README says: installs React.tla with tlasm into an empty project, checks the
// README's specs there, and runs its components on real React.
//   node tests/readme.mjs [--release TAG]
// Without --release it installs HEAD, tagged as the version in tlasm.json, from
// a local clone. With it, it installs from GitHub and expects TAG.
// Set TLC_JAR to check the specs with TLC too.
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const release = process.argv[2] === '--release' ? process.argv[3] : null;
const git = (...args) => execFileSync('git', args, { encoding: 'utf8' }).trim();
// A release is checked against the README it was tagged with.
if (release) git('-C', root, 'fetch', '-q', '--depth=1', 'origin', 'tag', release);
const read = (file) => (release ? git('-C', root, 'show', `${release}:${file}`) + '\n'
  : readFileSync(join(root, file), 'utf8'));
const manyan = process.env.MANYAN ?? 'manyan';
const github = 'https://github.com/soasme/React.tla';

// The code blocks that the README names: "`NAME`:" and then the block.
const blocks = Object.fromEntries(
  [...read('README.md').matchAll(/`([\w.]+)`:\n\n```\w*\n([\s\S]*?\n)```/g)].map((m) => [m[1], m[2]]));
const block = (name) => blocks[name] ?? assert.fail(`README.md has no block for ${name}`);

const tmp = mkdtempSync(join(tmpdir(), 'react-tla-'));
process.on('exit', () => rmSync(tmp, { recursive: true, force: true }));
const project = mkdtempSync(join(tmp, 'project-'));
const run = (cmd, args, status = 0) => {
  const r = spawnSync(cmd, args, { cwd: project, encoding: 'utf8', maxBuffer: 1 << 26 });
  assert.equal(r.status, status, `${cmd} ${args.join(' ')}\n${r.stdout}${r.stderr}`);
  return r.stdout;
};
const file = (name) => JSON.parse(readFileSync(join(project, name), 'utf8'));

let url = github;
const tag = release ?? `v${JSON.parse(read('tlasm.json')).version}`;
if (!release) {
  const clone = join(tmp, 'React.tla');
  git('clone', '-q', '--no-tags', root, clone);
  git('-C', clone, 'checkout', '-q', '--detach', git('-C', root, 'rev-parse', 'HEAD'));
  git('-C', clone, 'tag', tag);
  url = `file://${clone}`;
}

run(manyan, ['-add', url]);
assert.deepEqual(file('tlasm.json'), JSON.parse(block('tlasm.json').replace(github, url)));
const locked = file('tlasm.lock').packages.React;
assert.equal(locked.tag, tag);
const commit = release
  ? git('ls-remote', github, `refs/tags/${tag}`).split('\t')[0]
  : git('-C', root, 'rev-parse', 'HEAD');
assert.equal(locked.commit, commit);
run(manyan, ['-sync', '-locked']);
console.log(`ok   tlasm installed React ${tag} from ${release ? 'GitHub' : 'a local clone'}`);

// Check a spec, which must pass or violate the invariant `violated`.
function check(spec, cfg, violated) {
  writeFileSync(join(project, `${spec}.tla`), block(`${spec}.tla`));
  writeFileSync(join(project, `${spec}.cfg`), cfg);
  const checkers = [['Manyan', manyan, ['-noGenerateSpecTE']]];
  if (process.env.TLC_JAR) {
    checkers.push(['TLC', 'java', ['-DTLA-Library=tlasm_modules', '-cp', process.env.TLC_JAR,
      'tlc2.TLC', '-noGenerateSpecTE']]);
  }
  for (const [name, cmd, args] of checkers) {
    const out = run(cmd, [...args, `${spec}.tla`], violated ? 12 : 0);
    if (violated) assert.match(out, new RegExp(`Invariant ${violated} is violated`));
    console.log(`ok   ${spec} under ${name}: ${violated ? `${violated} is violated` : 'no error'}`);
  }
}

check('Toggle', block('Toggle.cfg'));
const search = block('Search.cfg');
assert.match(search, /Fixed = FALSE/);
check('Search', search, 'ShowsCurrentQuery');
check('Search', search.replace('Fixed = FALSE', 'Fixed = TRUE'));

// The components themselves, on each React version under StrictMode: click,
// then let the responses arrive newest first.
const { transformSync } = createRequire(join(root, 'tests/readme/package.json'))('esbuild');
const effect = /  useEffect\([\s\S]*?\}, \[query\]\);\n/;
const component = block('Search.jsx');
assert.match(component, effect);
const fixed = component.replace(effect, block('Fix.jsx'));

for (const version of JSON.parse(read('tests/conformance/versions.json')).react) {
  const load = createRequire(join(root, `tests/conformance/react-${version}/package.json`));
  const { JSDOM } = load('jsdom');
  const { window } = new JSDOM('');
  Object.assign(globalThis, { window, document: window.document, IS_REACT_ACT_ENVIRONMENT: true });
  const React = load('react');
  const { createRoot } = load('react-dom/client');
  for (const [name, source, shown] of [['Search', component, '1'], ['fixed Search', fixed, '2']]) {
    const requests = [];
    const Search = new Function('React', 'useState', 'useEffect', 'fetchResults',
      `${transformSync(source, { loader: 'jsx' }).code}; return Search;`)(
      React, React.useState, React.useEffect,
      (query) => new Promise((resolve) => requests.push({ query, resolve })));
    const container = document.createElement('div');
    const app = createRoot(container);
    await React.act(() => app.render(React.createElement(React.StrictMode, null, React.createElement(Search))));
    const button = container.querySelector('button');
    await React.act(() => button.click());
    for (const { query, resolve } of requests.reverse()) await React.act(async () => resolve(query));
    assert.equal(button.textContent, shown);
    await React.act(() => app.unmount());
    console.log(`ok   ${name} on React ${version} shows the results of query ${shown} for query 2`);
  }
}

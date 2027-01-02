// Compares the models with real React: for every scenario, React version and
// mode, the set of logs Manyan's model allows must equal the set real React
// produces.   [SHARD=K/N] node run.mjs [--tlc TLA2TOOLS.jar] [--swap] [SCENARIO...]
// --swap checks the suite itself: it gives React 18 the model of 19 and the
// other way round, and passes only if every such check finds a difference.
import { execFile } from 'node:child_process';
import { mkdirSync, readFileSync, readdirSync, writeFileSync, copyFileSync } from 'node:fs';
import { availableParallelism } from 'node:os';
import { dirname, join, basename, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const modules = join(here, '../../modules');
const build = join(here, '../../build/conformance');
const versions = JSON.parse(readFileSync(join(here, 'versions.json'), 'utf8'));
const manyan = process.env.MANYAN ?? 'manyan';

const args = process.argv.slice(2);
const tlc = args[0] === '--tlc' ? resolve(args.splice(0, 2)[1]) : null;
const swap = args[0] === '--swap' && !!args.shift();
// SHARD=1/2 runs every second scenario of the list, so that CI can run it in parts.
const [shard, shards] = (process.env.SHARD || '1/1').split('/').map(Number);
const names = args.length ? args
  : readdirSync(join(here, 'scenarios')).map((f) => basename(f, '.json')).sort()
    .filter((_, i) => i % shards === shard - 1);

const sh = (cmd, argv, options = {}) => new Promise((done) => {
  execFile(cmd, argv, { maxBuffer: 1 << 26, timeout: 600_000, ...options },
    (error, stdout, stderr) => done({ error, stdout, stderr }));
});

// A JSON value as a TLA+ expression.
function tla(v) {
  if (Array.isArray(v)) return `<<${v.map(tla).join(', ')}>>`;
  if (typeof v === 'object') {
    const fields = Object.entries(v);
    return fields.length ? `[${fields.map(([k, x]) => `${k} |-> ${tla(x)}`).join(', ')}]` : '[none |-> 0]';
  }
  if (typeof v === 'boolean') return v ? 'TRUE' : 'FALSE';
  return JSON.stringify(v);
}

// Key order and the placeholder for "no hooks" differ between the two sides.
const canonical = (v) => {
  if (Array.isArray(v)) return v.map(canonical);
  if (v && typeof v === 'object') {
    return Object.fromEntries(Object.keys(v).filter((k) => k !== 'none').sort()
      .map((k) => [k, canonical(v[k])]));
  }
  return v;
};
// What React renders when server rendering aborts or hydration fails differs
// between versions and builds (dev builds re-render components to capture
// stacks), so up to a recoverable error only effects and events are compared.
const comparable = (log) => {
  if (!log.some((x) => x.e === 'recoverable')) return log;
  const to = log.findIndex((x) => x.e === 'recoverable');
  return log.filter((x, i) => i > to || (x.e !== 'render' && x.e !== 'memo'));
};
// React's useId strings and the model's ids look nothing alike: what counts is
// which values are equal, so each is numbered in order of first appearance.
const isId = (v) => (typeof v === 'string' && /^(:[rR][0-9a-zA-Z]*:|_[rR]_[0-9a-zA-Z]*_)$/.test(v))
  || (!!v && typeof v === 'object' && 'useId' in v);
const numbered = (v, seen = new Map()) => {
  if (isId(v)) {
    const text = JSON.stringify(v);
    if (!seen.has(text)) seen.set(text, `id${seen.size + 1}`);
    return seen.get(text);
  }
  if (Array.isArray(v)) return v.map((x) => numbered(x, seen));
  if (v && typeof v === 'object') {
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, numbered(x, seen)]));
  }
  return v;
};
const key = (log) => JSON.stringify(numbered(canonical(comparable(log))));

async function model(name, scenario, major, mode, checker) {
  const strict = mode === 'strict';
  const dir = join(build, checker, `${name}-${major}-${mode}`);
  mkdirSync(dir, { recursive: true });
  for (const f of readdirSync(modules)) copyFileSync(join(modules, f), join(dir, f));
  copyFileSync(join(here, 'Scenario.tla'), join(dir, 'Scenario.tla'));
  writeFileSync(join(dir, 'MC.tla'),
    `---- MODULE MC ----\nEXTENDS Scenario\nMCS == ${tla({ steps: [], ...scenario })}\n====\n`);
  writeFileSync(join(dir, 'MC.cfg'), `INIT ScnInit
NEXT ScnNext
INVARIANT Report
CONSTANTS
  ReactMajor = ${major}
  StrictMode = ${strict ? 'TRUE' : 'FALSE'}
  Trace = TRUE
  S <- MCS
  RootElement <- ScnRoot
  InitialWorld <- ScnWorld
  Render <- ScnRender
  InitState <- ScnInitState
  Do <- ScnDo
  Apply <- ScnApply
  Env <- NoEnv
`);
  const { error, stdout, stderr } = checker === 'tlc'
    ? await sh('java', ['-cp', tlc, 'tlc2.TLC', '-deadlock', '-workers', '1', 'MC'], { cwd: dir })
    : await sh(manyan, ['-deadlock', '-workers', '1', 'MC.tla'], { cwd: dir });
  if (error) throw new Error(`${checker} failed in ${dir}:\n${stdout}${stderr}`);
  const logs = [...stdout.matchAll(/^<<"LOG", (".*")>>$/gm)].map((m) => JSON.parse(JSON.parse(m[1])));
  return new Set(logs.map(key));
}

async function real(name, version, mode) {
  const env = { ...process.env, NODE_ENV: mode === 'prod' ? 'production' : 'development' };
  const { error, stdout, stderr } = await sh(process.execPath,
    [join(here, 'react.mjs'), join(here, 'scenarios', `${name}.json`), join(here, `react-${version}`), mode], { env });
  if (error) throw new Error(`React ${version} failed on ${name}:\n${stderr}`);
  return new Set(JSON.parse(stdout).map(key));
}

const screen = (tree) => tree.map((n) => `${n.c}${n.k}${JSON.stringify(n.s)}`).join(' ');
const show = (log) => JSON.parse(log).map((x) => x.e === 'ui'
  ? `ui ${x.screens.map(screen).join(' | ')}`
  : [x.e, x.c + x.k, x.id, x.d && JSON.stringify(x.d)].filter(Boolean).join(' ')).join('; ');

// A production build behaves as the model without StrictMode.
async function check(name, version, mode) {
  const scenario = JSON.parse(readFileSync(join(here, 'scenarios', `${name}.json`), 'utf8'));
  delete scenario.about;
  const own = Number(version.split('.')[0]);
  const major = swap ? 37 - own : own;  // 18 <-> 19
  const label = `${name} on React ${version} ${mode}`;
  const [observed, ...allowed] = await Promise.all([
    real(name, version, mode),
    model(name, scenario, major, mode, 'manyan'),
    ...(tlc ? [model(name, scenario, major, mode, 'tlc')] : []),
  ]);
  const problems = [];
  allowed.forEach((logs, i) => {
    const checker = ['Manyan', 'TLC'][i];
    for (const log of observed) {
      if (!logs.has(log)) problems.push(`React did what ${checker}'s model does not allow:\n    ${show(log)}`);
    }
    for (const log of logs) {
      if (!observed.has(log)) problems.push(`${checker}'s model allows what React never did:\n    ${show(log)}`);
    }
  });
  const ok = swap ? problems.length > 0 : problems.length === 0;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${label}${swap ? ` differs from the model of React ${major}` : ''} (${observed.size} runs)`);
  if (!ok) for (const p of problems.slice(0, 4)) console.log(`  ${p}`);
  return ok;
}

// A scenario of what only React 19 has lists the majors it is for.
const jobs = names.flatMap((n) => {
  const { versions: only } = JSON.parse(readFileSync(join(here, 'scenarios', `${n}.json`), 'utf8'));
  return versions.react.flatMap((v) => {
    if (only && !only.includes(Number(v.split('.')[0]))) {
      console.log(`skip ${n} on React ${v}: not in this version`);
      return [];
    }
    return ['plain', 'strict', 'prod'].map((m) => [n, v, m]);
  });
});
const results = [];
let next = 0;
await Promise.all(Array.from({ length: Math.max(1, availableParallelism() >> 1) }, async () => {
  while (next < jobs.length) {
    const job = jobs[next++];
    results.push(await check(...job).catch((e) => (console.log(e.message), false)));
  }
}));
const failed = results.filter((ok) => !ok).length;
console.log(`${results.length - failed} of ${results.length} conformance checks passed`);
process.exit(failed ? 1 : 0);

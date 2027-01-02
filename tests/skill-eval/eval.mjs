// Runs Manyan on every generated model under <results-dir>/<case>/{buggy,fixed}/.
//   node tests/skill-eval/eval.mjs <results-dir>
import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const resultsDir = process.argv[2];
if (!resultsDir) {
  console.error('usage: node tests/skill-eval/eval.mjs <results-dir>');
  process.exit(2);
}

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '../..');
const manyan = process.env.MANYAN ?? 'manyan';
const library = `-DTLA-Library=${join(root, 'modules')}`;
const casesDir = join(here, 'cases');

function runOne(dir) {
  const spec = join(dir, 'Model.tla');
  const cfg = join(dir, 'Model.cfg');
  if (!existsSync(spec) || !existsSync(cfg)) {
    return { status: null, outcome: 'missing', violated: null, generated: null, distinct: null };
  }
  const run = spawnSync(
    manyan,
    [library, '-noGenerateSpecTE', '-config', 'Model.cfg', 'Model.tla'],
    { cwd: dir, encoding: 'utf8', timeout: 60_000, maxBuffer: 1 << 24 },
  );
  const out = (run.stdout ?? '') + (run.stderr ?? '');
  const invMatch = out.match(/Invariant (\S+) is violated/);
  const countMatch = out.match(/(\d+) states generated, (\d+) distinct states found/);
  let outcome = 'error';
  if (run.error?.code === 'ETIMEDOUT') outcome = 'timeout';
  else if (run.status === 0) outcome = 'pass';
  else if (run.status === 12) outcome = 'violation';
  return {
    status: run.status,
    outcome,
    violated: invMatch ? invMatch[1] : null,
    generated: countMatch ? Number(countMatch[1]) : null,
    distinct: countMatch ? Number(countMatch[2]) : null,
    error: outcome === 'error' || outcome === 'timeout' ? out.trim().slice(0, 400) : null,
  };
}

const caseIds = readdirSync(casesDir).sort();
const summary = [];
for (const id of caseIds) {
  const meta = JSON.parse(readFileSync(join(casesDir, id, 'case.json'), 'utf8'));
  const buggy = runOne(join(resultsDir, id, 'buggy'));
  const fixed = runOne(join(resultsDir, id, 'fixed'));
  summary.push({ id, title: meta.title, buggy, fixed });
}

console.log(JSON.stringify(summary, null, 2));

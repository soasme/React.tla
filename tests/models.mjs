// Checks the models that tlasm.json lists, with Manyan, or with TLC:
//   node tests/models.mjs [--tlc TLA2TOOLS.jar]
// SHARD=2/2 checks every second model, so that CI can run the list in parts.
// `manyan -test` does not find a package's own modules from another directory,
// so this passes them as a library.
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const tlc = process.argv[2] === '--tlc' ? resolve(process.argv[3]) : null;
const library = `-DTLA-Library=${join(root, 'modules')}`;
const exitStatus = { success: 0, 'assumption failure': 10, 'safety failure': 12 };

const check = (spec) => {
  const [cmd, args] = tlc
    ? ['java', [library, '-cp', tlc, 'tlc2.TLC', '-workers', '1', '-noGenerateSpecTE', '-metadir', join(root, 'build/states', basename(spec))]]
    : [process.env.MANYAN ?? 'manyan', [library, '-noGenerateSpecTE']];
  return spawnSync(cmd, [...args, basename(spec)], { cwd: join(root, dirname(spec)), encoding: 'utf8', maxBuffer: 1 << 26 });
};

const [shard, shards] = (process.env.SHARD || '1/1').split('/').map(Number);
const listed = JSON.parse(readFileSync(join(root, 'tlasm.json'))).models;

let failed = 0;
for (const { spec, result = 'success' } of listed.filter((_, i) => i % shards === shard - 1)) {
  const run = check(spec);
  const ok = run.status === exitStatus[result];
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${spec} (${result})`);
  if (!ok) {
    failed++;
    console.log(`exit ${run.status}\n${run.stdout}${run.stderr}`);
  }
}
// What React 19 added must fail under ReactMajor = 18, and say why.
for (const [spec, why] of [
  ['React18RefCleanup', 'RefCallbackWithCleanup needs ReactMajor = 19'],
  ['React18Deferred', 'UseDeferredValueFrom needs ReactMajor = 19'],
  ['React18Optimistic', 'UseOptimistic needs ReactMajor = 19'],
  ['React18ActionState', 'DispatchAction needs ReactMajor = 19'],
  ['React18FormStatus', 'Form needs ReactMajor = 19'],
  ['React18Activity', 'Activity needs ReactMajor = 19'],
].filter(() => shard === 1)) {
  const run = check(`tests/models/${spec}.tla`);
  const ok = run.status !== 0 && (run.stdout + run.stderr).includes(why);
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${spec} (${why})`);
  if (!ok) {
    failed++;
    console.log(`exit ${run.status}\n${run.stdout}${run.stderr}`);
  }
}
process.exit(failed ? 1 : 0);

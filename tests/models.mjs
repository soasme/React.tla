// Checks the models that tlasm.json lists, with Manyan, or with TLC:
//   node tests/models.mjs [--tlc TLA2TOOLS.jar]
// SHARD=2/2 checks every second model, so that CI can run the list in parts.
// It also fails for a .cfg under examples/ that no model in tlasm.json uses.
// `manyan -test` does not find a package's own modules from another directory,
// so this passes them as a library.
import { spawnSync } from 'node:child_process';
import { readdirSync, readFileSync } from 'node:fs';
import { basename, dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const tlc = process.argv[2] === '--tlc' ? resolve(process.argv[3]) : null;
const library = `-DTLA-Library=${join(root, 'modules')}`;
const exitStatus = { success: 0, 'assumption failure': 10, 'safety failure': 12 };

// As in tlasm, a model's config defaults to its module's path with .cfg.
const configOf = (spec) => spec.replace(/\.tla$/, '.cfg');

const check = (spec, config = configOf(spec)) => {
  const [cmd, args] = tlc
    ? ['java', [library, '-cp', tlc, 'tlc2.TLC', '-workers', '1', '-noGenerateSpecTE', '-metadir', join(root, 'build/states', basename(config))]]
    : [process.env.MANYAN ?? 'manyan', [library, '-noGenerateSpecTE']];
  return spawnSync(cmd, [...args, '-config', relative(dirname(spec), config), basename(spec)], { cwd: join(root, dirname(spec)), encoding: 'utf8', maxBuffer: 1 << 26 });
};

const [shard, shards] = (process.env.SHARD || '1/1').split('/').map(Number);
const listed = JSON.parse(readFileSync(join(root, 'tlasm.json'))).models;

let failed = 0;
const used = new Set(listed.map(({ spec, config = configOf(spec) }) => config));
for (const file of readdirSync(join(root, 'examples'), { recursive: true }).sort()) {
  const config = `examples/${file}`;
  if (!file.endsWith('.cfg') || /(^|\/)(node_modules|tlasm_modules)\//.test(file) || used.has(config)) continue;
  failed++;
  console.log(`FAIL ${config} is not the config of any model in tlasm.json`);
}
for (const { spec, config = configOf(spec), result = 'success' } of listed.filter((_, i) => i % shards === shard - 1)) {
  const start = Date.now();
  const run = check(spec, config);
  const ok = run.status === exitStatus[result];
  const name = config === configOf(spec) ? spec : `${spec} with ${basename(config)}`;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name} (${result}) ${Math.round((Date.now() - start) / 1000)}s`);
  if (!ok) {
    failed++;
    console.log(`exit ${run.status}\n${run.stdout}${run.stderr}`);
  }
}
// What React 19 added must fail under ReactMajor = 18, and what is not modelled
// must fail too, each saying why.
for (const [spec, why] of [
  ['React18RefCleanup', 'RefCallbackWithCleanup needs ReactMajor = 19'],
  ['React18Deferred', 'UseDeferredValueFrom needs ReactMajor = 19'],
  ['React18Optimistic', 'UseOptimistic needs ReactMajor = 19'],
  ['React18ActionState', 'DispatchAction needs ReactMajor = 19'],
  ['React18FormStatus', 'Form needs ReactMajor = 19'],
  ['React18Activity', 'Activity needs ReactMajor = 19'],
  ['React18EffectEvent', 'UseEffectEvent needs ReactMajor = 19'],
  ['FlushSyncInEffect', 'FlushSync is for a handler or a task'],
  ['DuplicateKey', 'Two siblings have the same key'],
  ['EmptyOutcomes', 'WithOutcomes needs at least one outcome'],
  ['CallbackInFunction', 'WithCallback is for a class component: useState has no callback'],
  ['ContextInFunction', 'WithContext is for a class component, and context is not a field of its state'],
  ['React19FindDOMNode', 'ReactDOM.findDOMNode was removed in React 19'],
  ['React19RemovedApi', 'ReactDOM.render was removed in React 19'],
  ['ServerSuspendOutside', 'A component suspended outside Suspense in server rendering'],
  ['RerenderInClass', 'Rerender is for a function component'],
  ['RerenderOtherComponent', 'Cannot update another component while rendering'],
  ['RerenderBadHook', 'Rerender hook must be a state hook of this component'],
  ['RerenderEmpty', 'Rerender needs at least one update'],
  ['RerenderNonStateUpdate', 'Rerender only accepts Set, Update, or Reduce'],
  ['RerenderTransition', 'Rerender updates cannot be wrapped in Transition'],
  ['RenderSideEffectState', 'WithSideEffect only accepts world writes, SetRef, tasks, Cancel, Resolve, SetWorld, Listen, or Unlisten'],
  ['RenderSideEffectFlush', 'FlushSync cannot be used in WithSideEffect during render'],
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

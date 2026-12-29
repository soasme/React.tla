// Checks each invariant of AnimatePresence.tla on each setup, on React 18 and 19, StrictMode on and
// off, and compares the exit status with what is expected (0: holds, 12: violated).
//   node run.mjs            every setup (336 runs, about 10 minutes)
//   node run.mjs --one 'Mode="sync" CleanupAnim=FALSE' NoEarlyExitComplete   one run, prints Manyan's output
// Needs manyan 0.38.0 and the modules of this repository (../../modules), or `manyan -add` done here.
import { spawn } from 'node:child_process';
import { cpSync, mkdtempSync, readFileSync, writeFileSync, rmSync, existsSync } from 'node:fs';
import { tmpdir, cpus } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const library = existsSync(join(here, 'tlasm_modules')) ? join(here, 'tlasm_modules') : join(here, '../../modules');
const INVARIANTS = ['NoZombies', 'ShowsPresent', 'NoRemount', 'NoPrematureRemoval', 'NoEarlyExitComplete', 'NoLostExitComplete'];

function run(consts, invariant) {
  const dir = mkdtempSync(join(tmpdir(), 'ap-'));
  let cfg = readFileSync(join(here, 'AnimatePresence.cfg'), 'utf8').replace(/^INVARIANT .*\n/gm, '');
  for (const kv of consts.split(' ').filter(Boolean)) {
    const [k, ...v] = kv.split('=');
    cfg = cfg.replace(new RegExp(`^  ${k} = .*$`, 'm'), `  ${k} = ${v.join('=')}`);
  }
  writeFileSync(join(dir, 'AnimatePresence.cfg'), cfg + `INVARIANT ${invariant}\n`);
  cpSync(join(here, 'AnimatePresence.tla'), join(dir, 'AnimatePresence.tla'));
  return new Promise((resolve) => {
    let out = '';
    const p = spawn('manyan', [`-DTLA-Library=${library}`, '-noGenerateSpecTE', 'AnimatePresence.tla'], { cwd: dir });
    p.stdout.on('data', (d) => (out += d)); p.stderr.on('data', (d) => (out += d));
    p.on('close', (code) => { rmSync(dir, { recursive: true, force: true }); resolve({ code, out }); });
  });
}

if (process.argv[2] === '--one') {
  const r = await run(process.argv[3], process.argv[4]);
  console.log(r.out); process.exit(r.code);
}

// What is expected. The setups: Mode, CleanupAnim (the child clears its timer), LayoutExit (the child
// calls safeToRemove in a layout effect), Registers (the child uses usePresence), Fixed.
function expected(s, inv) {
  if (s.Fixed === 'TRUE') return 0;
  if (inv === 'NoZombies' || inv === 'ShowsPresent') return s.LayoutExit === 'TRUE' && s.Registers === 'TRUE' ? 12 : 0;
  if (inv === 'NoPrematureRemoval') return s.CleanupAnim === 'FALSE' && s.LayoutExit === 'FALSE' && s.Registers === 'TRUE' ? 12 : 0;
  if (inv === 'NoEarlyExitComplete') return s.Mode === '"sync"' && s.LayoutExit === 'FALSE' ? 12 : 0;
  return 0;
}

const setups = [];
for (const Mode of ['"sync"', '"wait"']) for (const React of [18, 19]) for (const Strict of ['FALSE', 'TRUE']) {
  for (const CleanupAnim of ['TRUE', 'FALSE']) for (const LayoutExit of ['FALSE', 'TRUE'])
    setups.push({ Mode, CleanupAnim, LayoutExit, Registers: 'TRUE', Fixed: 'FALSE', React, Strict });
  setups.push({ Mode, CleanupAnim: 'TRUE', LayoutExit: 'FALSE', Registers: 'FALSE', Fixed: 'FALSE', React, Strict });
  for (const LayoutExit of ['FALSE', 'TRUE'])
    setups.push({ Mode, CleanupAnim: 'FALSE', LayoutExit, Registers: 'TRUE', Fixed: 'TRUE', React, Strict });
}
const jobs = setups.flatMap((s) => INVARIANTS.map((inv) => ({ s, inv })));
let bad = 0, next = 0;
async function worker() {
  while (next < jobs.length) {
    const { s, inv } = jobs[next++];
    const consts = `Mode=${s.Mode} CleanupAnim=${s.CleanupAnim} LayoutExit=${s.LayoutExit} Registers=${s.Registers} Fixed=${s.Fixed} ReactMajor=${s.React} StrictMode=${s.Strict} MaxEvents=4`;
    const { code, out } = await run(consts, inv);
    const want = expected(s, inv);
    if (code !== want) { bad++; console.log(out.split('\n').slice(-6).join('\n')); }
    console.log(`${s.Mode.padEnd(6)} CleanupAnim=${s.CleanupAnim.padEnd(5)} LayoutExit=${s.LayoutExit.padEnd(5)} Registers=${s.Registers.padEnd(5)} Fixed=${s.Fixed.padEnd(5)} React ${s.React} StrictMode=${s.Strict.padEnd(5)} ${inv.padEnd(20)} exit ${code} (expected ${want}) ${code === want ? 'ok' : 'UNEXPECTED'}`);
  }
}
await Promise.all(Array.from({ length: Math.max(2, cpus().length) }, worker));
console.log(bad ? `${bad} unexpected` : `all ${jobs.length} as expected`);
process.exit(bad ? 1 : 0);

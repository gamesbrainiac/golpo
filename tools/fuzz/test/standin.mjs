// A pretend fuzz test for run.test.mjs: behaves as its file name says, prints what `make fuzz` reads.
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';
import { basename } from 'node:path';

const [file] = process.argv.slice(2);
const mode = basename(file).replace('_fuzz_test.dart', '');
const base = Number(process.env.FUZZ_SEED_BASE);
console.log(`STANDIN ${mode} budget=${process.env.FUZZ_BUDGET_SECONDS} seed=${process.env.FUZZ_SEED_BASE} replaySeed="${process.env.FUZZ_SEED}" cwd=${process.cwd()}`);
const result = (cases, status, failures = 0) =>
  console.log(`FUZZ-RESULT name=${mode} cases=${cases} seeds=${base}..${base + Math.max(cases - 1, 0)} duration=1.5s failures=${failures} status=${status}`);
switch (mode) {
  case 'pass':
    result(123, 'PASS');
    break;
  case 'second':
    result(7, 'PASS');
    break;
  case 'fail':
    console.log(`FUZZ-FAILURE name=fail seed=${base + 4} (replay: FUZZ_SEED=${base + 4}) archive: bad-crc: accepted a package that breaks a documented rule`);
    result(50, 'FAIL', 1);
    process.exitCode = 1;
    break;
  case 'passbutexit':
    result(50, 'PASS');
    process.exitCode = 3;
    break;
  case 'nocases':
    result(0, 'PASS');
    break;
  case 'silent':
    break;
  case 'crash':
    console.error('Unhandled exception: boom');
    process.exitCode = 3;
    break;
  case 'died':
    // Like a native crash: the journal of the case in progress stays, the process dies without a result line.
    mkdirSync('build/fuzz', { recursive: true });
    writeFileSync('build/fuzz/died-current-seed.txt', String(base + 41));
    writeFileSync('build/fuzz/died-current-input.js', 'function search() {}');
    process.kill(process.pid, 'SIGABRT');
    break;
  case 'hang': {
    const child = spawn('sleep', ['300'], { stdio: 'ignore' });
    writeFileSync(process.env.STANDIN_PIDFILE, String(child.pid));
    setTimeout(() => {}, 300_000);
    break;
  }
  default:
    process.exitCode = 9;
}

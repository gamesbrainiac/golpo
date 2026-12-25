// Dispatcher for `npm test`: a known unit-suite name runs node --test, anything
// else goes to cucumber-js untouched.
import { spawnSync } from 'node:child_process';
import { readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const tools = join(dirname(fileURLToPath(import.meta.url)), '..');
const suites = { 'trace-parse': 'trace/test', trace: 'trace/test', 'docs-check': 'docs-check/test' };

function unitFiles(dir) {
  return readdirSync(join(tools, dir))
    .filter((f) => f.endsWith('.test.mjs'))
    .sort()
    .map((f) => join(tools, dir, f));
}

function run(cmd, args) {
  const r = spawnSync(cmd, args, { stdio: 'inherit', cwd: tools });
  process.exit(r.status ?? 1);
}

const args = process.argv.slice(2);
const [first] = args;
if (first === '--unit') {
  const files = readdirSync(tools, { withFileTypes: true })
    .filter((d) => d.isDirectory() && d.name !== 'node_modules')
    .flatMap((d) => {
      try {
        return unitFiles(join(d.name, 'test'));
      } catch {
        return [];
      }
    });
  run(process.execPath, ['--test', ...files]);
} else if (first && suites[first]) {
  run(process.execPath, ['--test', ...unitFiles(suites[first])]);
} else {
  run(join(tools, 'node_modules/.bin/cucumber-js'), args);
}

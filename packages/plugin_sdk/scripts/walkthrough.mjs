// Entry of `npm run test:walkthrough`: the CI runner for WALKTHROUGH.md. It takes the commands from the document
// (every line of its `sh` blocks, see dist/docs/walkthrough.js), runs them in order in a fresh temporary folder under
// os.tmpdir(), with `golpo-plugin` bound to this package's bin, and stops at the first command that exits non-zero,
// printing that command and its output. npm runs offline, so a step that needs the network fails. The temporary folder
// is removed at the end whatever happened.
//
// A `cd <dir>` line is applied by this runner, because each command runs in its own shell.
import { spawnSync } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { delimiter, dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { extractWalkthroughCommands } from '../dist/docs/walkthrough.js';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const walkthrough = resolve(packageRoot, 'WALKTHROUGH.md');
const bin = resolve(packageRoot, 'bin', 'golpo-plugin.js');

const quote = (text) => `'${text.replace(/'/g, `'\\''`)}'`;

function fail(where, command, detail) {
  console.error(`walkthrough failed at ${where}`);
  console.error(`$ ${command}`);
  console.error(detail);
  process.exitCode = 1;
}

const commands = extractWalkthroughCommands(readFileSync(walkthrough, 'utf8'));
if (commands.length === 0) {
  console.error('walkthrough failed: WALKTHROUGH.md has no sh commands to run');
  process.exitCode = 1;
} else {
  const root = mkdtempSync(join(tmpdir(), 'golpo-walkthrough-'));
  try {
    const binDir = join(root, 'bin');
    mkdirSync(binDir);
    const shim = join(binDir, 'golpo-plugin');
    writeFileSync(shim, `#!/bin/sh\nexec ${quote(process.execPath)} ${quote(bin)} "$@"\n`);
    chmodSync(shim, 0o755);
    const env = {
      ...process.env,
      PATH: `${binDir}${delimiter}${process.env.PATH ?? ''}`,
      npm_config_offline: 'true',
      npm_config_audit: 'false',
      npm_config_fund: 'false',
      npm_config_update_notifier: 'false',
    };
    delete env.GOLPO_PLUGIN_KEY;
    let cwd = join(root, 'work');
    mkdirSync(cwd);
    let done = 0;
    for (const { line, text } of commands) {
      const where = `WALKTHROUGH.md:${line}`;
      const cd = /^cd(\s|$)/.exec(text);
      if (cd !== null) {
        const target = /^cd\s+(\S+)$/.exec(text);
        if (target === null) {
          fail(where, text, 'only `cd <directory>` is supported in the walkthrough');
          break;
        }
        const next = resolve(cwd, target[1]);
        if (!statSync(next, { throwIfNoEntry: false })?.isDirectory()) {
          fail(where, text, `no such directory: ${next}`);
          break;
        }
        cwd = next;
        console.log(`$ ${text}`);
        done++;
        continue;
      }
      console.log(`$ ${text}`);
      const result = spawnSync('/bin/sh', ['-c', text], { cwd, env, encoding: 'utf8' });
      if (result.error !== undefined || result.status !== 0) {
        const status = result.error !== undefined ? result.error.message : `exit ${result.status ?? `signal ${result.signal}`}`;
        fail(where, text, `${status}\n${result.stdout ?? ''}${result.stderr ?? ''}`);
        break;
      }
      process.stdout.write(result.stdout ?? '');
      process.stderr.write(result.stderr ?? '');
      done++;
    }
    if (process.exitCode !== 1) console.log(`walkthrough passed: ${done} of ${commands.length} commands ran in a clean temporary folder`);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

// A throwaway tagged repository, stand-in build stages and a throwaway "neutral folder" for the build step (task 4.6).
// Nothing here starts Flutter, Gradle or Xcode: a stage is a node one-liner that writes made-up artefacts in the copy.
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileName } from '../android-open-check.mjs';
import { ipaName } from '../assets.mjs';
import { expectedFiles } from '../build-step.mjs';
import { PIN_FILES, TOOLCHAIN } from '../provenance.mjs';
import { parsePins } from '../toolchain.mjs';

const GIT = ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', '-c', 'tag.gpgsign=false'];
export const VERSIONS_ENV = 'FLUTTER_VERSION=3.50.2\nDART_VERSION=3.14.2\nNODE_VERSION=24.8.0\nJDK_VERSION=17\nANDROID_BUILD_TOOLS=36.0.0\n';
export const TOOLS = { flutter: '3.50.2', dart: '3.14.2', node: '24.8.0', jdk: '17.0.5', androidBuildTools: '36.0.0', xcode: '27.3' };

export function createBuildRepo({ tag = 'v1.4.0', tagIt = true } = {}) {
  const base = mkdtempSync(join(tmpdir(), 'golpo-buildstep-'));
  const root = join(base, 'checkout');
  mkdirSync(root);
  const git = (...args) => {
    const r = spawnSync('git', ['-C', root, ...GIT, ...args], { encoding: 'utf8' });
    if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  git('init', '-q', '-b', 'main');
  for (const file of PIN_FILES) {
    mkdirSync(dirname(join(root, file)), { recursive: true });
    writeFileSync(join(root, file), file === 'tools/versions.env' ? VERSIONS_ENV : `pin ${file}\n`);
  }
  writeFileSync(join(root, '.gitignore'), 'build/\n');
  git('add', '-A');
  git('commit', '-q', '-m', 'chore: start');
  if (tagIt) git('tag', tag);
  // an uncommitted file that must never get into a build
  writeFileSync(join(root, 'uncommitted-secret.txt'), 'not committed');
  const commit = git('rev-parse', 'HEAD');
  return { base, root, git, commit, buildDir: join(base, 'golpo-build'), cleanup: () => rmSync(base, { recursive: true, force: true }) };
}

/** A stage that runs `code` (JavaScript, as `node -e`) in the copy; `log` is where it appends its id. */
const stage = (id, code) => ({ id, title: `stand-in ${id}`, command: process.execPath, args: ['-e', code] });

const WRITE = `
const { mkdirSync, writeFileSync, appendFileSync } = require('node:fs');
const { dirname, join } = require('node:path');
const { execFileSync } = require('node:child_process');
function put(rel, text) { mkdirSync(dirname(rel), { recursive: true }); writeFileSync(rel, text); }
function record(dir, files) {
  const commit = execFileSync('git', ['rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
  const dirty = execFileSync('git', ['status', '--porcelain', '--untracked-files=normal'], { encoding: 'utf8' }).trim() !== '';
  put(join(dir, 'BUILD-RECORD.json'), JSON.stringify({ format: 1, commit, clean: !dirty, files: {} }));
}
`;

/**
 * Stand-in stages for version `1.4.0`. `log` is a file all stages append to; options:
 * fail: id of the stage that exits 1; dirty: id of a stage that writes an untracked file into the source;
 * extra: { 'android-open': 'js code run after the files were made' }; seesCheckout: a stage writes `cwd` and `ls` to `seen.json`.
 */
export function standInStages({ version = '1.4.0', log, fail, dirty, extra = {}, interrupt } = {}) {
  const files = expectedFiles(version);
  const make = (id) => {
    const list = files[id];
    const body = list.map((f) => (f.endsWith('.xcarchive') ? `mkdirSync(join('build/release/${id}', ${JSON.stringify(f)}, 'Products'), { recursive: true }); put(join('build/release/${id}', ${JSON.stringify(f)}, 'Info.plist'), 'plist');` : f === 'BUILD-RECORD.json' ? '' : `put(join('build/release/${id}', ${JSON.stringify(f)}), ${JSON.stringify(`stand-in ${f}`)});`)).join('\n');
    const rec = list.includes('BUILD-RECORD.json') ? `record('build/release/${id}');` : '';
    return stage(id, `${WRITE}
appendFileSync(${JSON.stringify(log)}, ${JSON.stringify(`${id} cwd=`)} + process.cwd() + ' PWD=' + process.env.PWD + ' PUB_CACHE=' + process.env.PUB_CACHE + '\\n');
${fail === id ? 'process.exit(1);' : ''}
${interrupt === id ? "process.kill(process.ppid, 'SIGTERM'); setTimeout(() => {}, 5000);" : ''}
${dirty === id ? "put('stray-file.txt', 'x');" : ''}
${body}
${rec}
${extra[id] ?? ''}`);
  };
  return () => [stage('packages', `require('node:fs').appendFileSync(${JSON.stringify(log)}, 'packages\\n')`), make('android-store'), make('android-open'), make('ios-store'), make('ios-open')];
}

export const readLog = (log) => { try { return readFileSync(log, 'utf8').split('\n').filter(Boolean); } catch { return []; } };
export { fileName, ipaName, TOOLCHAIN, parsePins };

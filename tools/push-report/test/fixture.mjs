// A fixture repository for the push-report tests and scenarios: a base commit on `main`, then commits on `change`.
import { mkdirSync, mkdtempSync, rmSync, writeFileSync, unlinkSync, renameSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { spawnSync } from 'node:child_process';
import { report } from '../run.mjs';

export const git = (cwd, ...args) => {
  const r = spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', ...args], { cwd, encoding: 'utf8' });
  if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
  return r.stdout.trim();
};

export const CODEOWNERS = `# fixture
/.github/            @owner  # what runs on GitHub
/analysis_options.yaml @owner  # the analyzer and lint rules
/tools/coverage/thresholds.json @owner  # the lowest coverage each package may have
/tools/audit/allowed-licences.txt @owner  # the licences the audit accepts
/tools/trace/in-progress.txt @owner  # the capabilities the trace check enforces
/tools/trace/trace.mjs @owner  # the check that every scenario has a test
/lefthook.yml @owner  # [not yet] the git hooks
`;
export const ANALYSIS = `include: package:lints/recommended.yaml
analyzer:
  language:
    strict-casts: true
  errors:
    unused_import: error
  exclude:
    - "**/build/**"
linter:
  rules:
    - avoid_print
    - prefer_const_constructors
`;
export const THRESHOLDS = '{\n  "golpo_core": 85,\n  "app": 70\n}\n';

/** `{ root, write, remove, move, commit(subject), merge, report(opts), cleanup }`; HEAD is on `change`, `main` is the base. */
export function createFixture(extra = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'golpo-push-report-'));
  const root = join(dir, 'repo');
  mkdirSync(root);
  const write = (rel, text) => {
    mkdirSync(dirname(join(root, rel)), { recursive: true });
    writeFileSync(join(root, rel), text);
  };
  const files = {
    CODEOWNERS,
    'analysis_options.yaml': ANALYSIS,
    'tools/coverage/thresholds.json': THRESHOLDS,
    'tools/audit/allowed-licences.txt': '# list\nallow MIT | permissive\n',
    'tools/trace/in-progress.txt': '# list\nchange:one\nchange:two\n',
    'tools/trace/trace.mjs': '// trace\n',
    'app/lib/main.dart': 'void main() {}\n',
    'app/test/main_test.dart': "void main() {\n  test('starts', () {});\n  test('stops', () {});\n}\n",
    ...extra,
  };
  for (const [p, t] of Object.entries(files)) if (t !== null) write(p, t);
  git(root, 'init', '-q', '-b', 'main');
  git(root, 'add', '-A');
  git(root, 'commit', '-q', '-m', 'chore: base');
  git(root, 'checkout', '-q', '-b', 'change');
  return {
    root,
    write,
    remove: (rel) => unlinkSync(join(root, rel)),
    move: (from, to) => {
      mkdirSync(dirname(join(root, to)), { recursive: true });
      renameSync(join(root, from), join(root, to));
    },
    commit(subject = 'chore: change') {
      git(root, 'add', '-A');
      git(root, 'commit', '-q', '--allow-empty', '-m', subject);
      return git(root, 'rev-parse', 'HEAD');
    },
    git: (...a) => git(root, ...a),
    report: (opts = {}) => report({ root, base: 'main', ...opts }),
    cleanup: () => rmSync(dir, { recursive: true, force: true }),
  };
}

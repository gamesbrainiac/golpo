// Task 4.8: only the release commands of the owner read a secret (`npm test -- secrets-policy`). The policy is run on this
// repository, and on throwaway folders with one bad file each. Every value here is invented, and no file of a key is opened.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { ENTRIES, RELEASE_COMMANDS, checkSecrets, describe as say, isSecretName, kindOf, listFiles, scanFile } from '../secrets-policy.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const TIMEOUT = { timeout: 60_000 };
const base = realpathSync(mkdtempSync(join(tmpdir(), 'golpo-secrets-policy-')));
after(() => rmSync(base, { recursive: true, force: true }));

let count = 0;
/** A folder with these files, and what the policy finds in it, as `rule` or `rule name`. */
function repository(files) {
  const dir = join(base, `r${count++}`);
  for (const [file, text] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, file)), { recursive: true });
    writeFileSync(join(dir, file), text);
  }
  return dir;
}
const check = (files, entries = {}) => {
  const dir = repository(files);
  return checkSecrets(dir, { entries, files: Object.keys(files) });
};
const rules = (file, text) => [...new Set(check({ [file]: text }).map((f) => f.rule))].sort();
const workflow = (step, more = '') => `name: x\non:\n  push:\n    branches: [main]\n${more}jobs:\n  a:\n    runs-on: ubuntu-24.04\n    steps:\n      - name: a step\n${step}`;

describe('this repository', TIMEOUT, () => {
  it('has no file that reads, names or holds a secret without a reason', () => {
    const files = listFiles(root);
    for (const f of ['Makefile', '.github/workflows/ci.yml', 'docs/releasing.md', 'tools/release/sign-apk.mjs', 'tools/release/prepare.mjs']) assert.ok(files.includes(f), `${f} is looked at`);
    assert.deepEqual(checkSecrets(root, { files }).map(say), []);
  });
  it('would fail without the entries: each covers something that is really there', () => {
    const open = checkSecrets(root, { entries: {}, files: Object.keys(ENTRIES) });
    for (const file of Object.keys(ENTRIES)) assert.ok(open.some((f) => f.file === file), file);
  });
  it('lets only the two release commands read a secret without an entry, and they are planned', () => {
    assert.deepEqual([...RELEASE_COMMANDS], ['tools/release/release-publish.mjs', 'tools/release/release-publish.sh', 'tools/release/release-withdraw.mjs', 'tools/release/release-withdraw.sh']);
  });
  it('has the inventory in docs/releasing.md: every secret, the scope of the token, every command that takes one', () => {
    const text = readFileSync(join(root, 'docs/releasing.md'), 'utf8');
    const section = /^## The secrets of a release[\s\S]*?(?=^## )/m.exec(text)?.[0] ?? '';
    for (const secret of ['the Android key', 'the release signing key', 'the first-party plugin key', 'the password', 'the releases token']) assert.match(section, new RegExp(`^\\| ${secret}`, 'm'));
    assert.match(section, /only the releases repository/);
    assert.match(section, /`Contents: read and write`/);
    for (const name of ['release-publish', 'release-withdraw', ...Object.keys(ENTRIES).filter((f) => /^tools\/release\/sign-.*\.sh$/.test(f))]) assert.ok(section.includes(name), name);
    assert.doesNotMatch(section, /\/Users\/|\$HOME|(?:[0-9A-F]{2}:){8}|SHA256:\w/, 'no place, no fingerprint');
  });
  it('is a command that answers with its exit code', () => {
    const run = (dir) => spawnSync(process.execPath, [join(root, 'tools/release/secrets-policy.mjs'), dir], { encoding: 'utf8' });
    const bad = run(repository({ 'tools/x.sh': 'curl -H "Authorization: Bearer $GH_TOKEN" https://example.invalid\n' }));
    assert.equal(bad.status, 1, bad.stderr);
    assert.match(bad.stdout, /^tools\/x\.sh:1 {2}\[variable\] GH_TOKEN$/m);
    const good = run(root);
    assert.equal(good.status, 0, good.stdout);
  });
});

describe('a workflow that uses a secret', TIMEOUT, () => {
  const bad = {
    'secrets.X in env': workflow('        env:\n          A: ${{ secrets.ANDROID_KEY }}\n        run: echo\n'),
    'without spaces': workflow('        env:\n          A: ${{secrets.SOMETHING}}\n        run: echo\n'),
    "secrets['X']": workflow("        env:\n          A: ${{ secrets['SOMETHING'] }}\n        run: echo\n"),
    'in capitals': workflow('        env:\n          A: ${{ SECRETS.SOMETHING }}\n        run: echo\n'),
    'all of them': workflow('        env:\n          A: ${{ toJSON(secrets) }}\n        run: echo\n'),
    'in run': workflow('        run: |\n          echo ${{ secrets.SOMETHING }}\n'),
    'in an if without braces': workflow("        if: secrets.SOMETHING != ''\n        run: echo\n"),
    'the token of the run': workflow('        env:\n          A: ${{ github.token }}\n        run: echo\n'),
    'the token in brackets': workflow("        env:\n          A: ${{ github['token'] }}\n        run: echo\n"),
    'handed to another workflow': 'name: x\njobs:\n  a:\n    uses: ./.github/workflows/b.yml\n    secrets: inherit\n',
    'a secret variable': workflow('        run: cat "${RELEASE_KEY}"\n'),
    'a signing command': workflow('        run: tools/release/sign-apk.sh v1.4.0\n'),
    'the publish target': workflow('        run: make release-publish TAG=v1.4.0\n'),
    'what cannot be read': 'name: x\nenv: &a {b: c}\n',
  };
  for (const [what, text] of Object.entries(bad)) {
    it(what, () => {
      assert.deepEqual(rules('.github/workflows/x.yml', text), ['workflow']);
      assert.deepEqual(rules('.github/actions/x/action.yml', text), ['workflow']);
    });
  }
  it('no entry can allow it', () => {
    const file = '.github/workflows/x.yml';
    const found = check({ [file]: bad['secrets.X in env'] }, { [file]: { rules: ['workflow'], variables: ['ANDROID_KEY'], why: 'x' } });
    assert.ok(found.some((f) => f.rule === 'workflow') && found.some((f) => f.rule === 'entry'));
  });
  it('only the approved job prerelease may use the token of its run, word for word and in ci.yml', () => {
    const text = readFileSync(join(root, '.github/workflows/ci.yml'), 'utf8');
    assert.deepEqual(rules('.github/workflows/ci.yml', text), []);
    assert.deepEqual(rules('.github/workflows/other.yml', text), ['workflow']);
    assert.deepEqual(rules('.github/workflows/ci.yml', text.replace('--latest=false', '--latest')), ['workflow']);
    assert.deepEqual(rules('.github/workflows/ci.yml', text.replace('  docs:\n', '  docs:\n    env:\n      A: ${{ github.token }}\n')), ['workflow']);
  });
  it('a workflow without one passes, also when a comment or a name has the word', () => {
    assert.deepEqual(rules('.github/workflows/x.yml', workflow('        # never secrets.X here\n        run: make check # no secrets\n', '# no secrets.\n')), []);
  });
});

describe('a script that reads a secret', TIMEOUT, () => {
  const programs = {
    'process.env.X': 'const k = process.env.GOLPO_KEYSTORE;',
    'optional chaining': 'const k = process.env?.GOLPO_KEYSTORE;',
    "process.env['X']": "const k = process.env['GOLPO_KEYSTORE'];",
    'double quotes and spaces': 'const k = process . env [ "TOKEN" ];',
    'a template string': 'const k = process.env[`TOKEN`];',
    "process['env']": "const k = process['env'].GH_TOKEN;",
    destructuring: 'const { PATH, GH_TOKEN } = process.env;',
    'destructuring with another name': "const { GH_TOKEN: t = '', PATH } = process.env;",
    'destructuring over lines': 'const {\n  PATH,\n  GH_TOKEN,\n} = process.env;',
    'another name for the environment': 'const e = process.env;\nsend(e.GH_TOKEN);',
    'an imported environment': "import { env as e } from 'node:process';\nsend(e.GH_TOKEN);",
    'a parameter': 'export function main(argv, env = process.env) { return env.GH_TOKEN; }',
    'an option': 'export const f = (options) => options.env.RELEASE_PASSWORD;',
    'a name in a constant': "const NAME = 'GH_TOKEN';\nsend(process.env[NAME]);",
    'a list of names': "for (const n of ['PATH', 'GH_TOKEN']) send(process.env[n]);",
    'a name put together': "send(process.env['GH_' + 'TOK' + 'EN']);",
    'a template put together': 'send(process.env[`GH_${x}`]);',
    'after a comment on the same line': '/* x */ send(process.env.GH_TOKEN); // y',
  };
  for (const [what, text] of Object.entries(programs)) it(`JavaScript: ${what}`, () => assert.deepEqual(rules('tools/x/a.mjs', `${text}\n`), ['variable']));

  const shells = {
    '$X': 'cat $GOLPO_KEYSTORE', '${X}': 'cat "${GOLPO_KEYSTORE}"', '${X:-}': 'if [ -n "${GH_TOKEN:-}" ]; then echo; fi', '${X:?}': ': "${GH_TOKEN:?not set}"',
    'to itself': 'GH_TOKEN=${GH_TOKEN:-}\ncurl -H "$GH_TOKEN" x', printenv: 'printenv GH_TOKEN', export: 'export GH_TOKEN', 'before it is set': 'echo "$TOKEN"\nTOKEN=x',
  };
  for (const [what, text] of Object.entries(shells)) it(`shell: ${what}`, () => assert.deepEqual(rules('tools/x.sh', `#!/bin/sh\n${text}\n`), ['variable']));

  it('Makefile, Gradle, Dart, Python, a script without an ending, package.json', () => {
    assert.deepEqual(rules('Makefile', 'x: export A = $(value KEYSTORE)\nx:\n\t@true\n'), ['variable']);
    assert.deepEqual(rules('app/android/app/build.gradle.kts', 'val p = System.getenv("STORE_PASSWORD")\n'), ['variable']);
    assert.deepEqual(rules('app/android/app/build.gradle.kts', 'storePassword = x\n'), ['opens']);
    assert.deepEqual(rules('tools/x/bin/a.dart', "final k = Platform.environment['TOKEN'];\n"), ['variable']);
    assert.deepEqual(rules('tools/x.py', "k = os.environ['TOKEN']\n"), ['variable']);
    assert.deepEqual(rules('tools/x', '#!/usr/bin/env bash\necho "$TOKEN"\n'), ['variable']);
    assert.deepEqual(rules('tools/package.json', '{ "scripts": { "x": "echo $NPM_TOKEN" } }\n'), ['variable']);
  });

  it('opens a key, or asks for its password', () => {
    for (const text of ["import { createPrivateKey } from 'node:crypto';", "spawnSync('keytool', ['-list', '-keystore', file]);", "run(apksigner, ['sign', '--ks', file]);", 'process.stdin.setRawMode(true);']) assert.deepEqual(rules('tools/x.mjs', text), ['opens'], text);
    for (const text of ['keytool -list -keystore "$1"', 'apksigner sign --ks "$1" a.apk', 'openssl pkey -in "$1"', 'ssh-keygen -Y sign -f "$1" x', 'read -rs answer', 'golpo-plugin sign x --key "$1"']) assert.deepEqual(rules('tools/x.sh', text), ['opens'], text);
    assert.deepEqual(rules('tools/x.sh', 'ssh-keygen -Y verify -f a.pub -I a -n b -s c < d\napksigner verify --print-certs a.apk\n'), [], 'a check needs no key');
  });

  it("starts or imports one of the owner's signing commands", () => {
    for (const text of ["import { readKeyFile } from './sign-release.mjs';", "const m = await import('../release/signing-command.mjs');", "spawnSync('bash', [join(here, 'sign-apk.sh'), tag]);", 'execSync("tools/release/sign-apk.sh v1 --in x");', "spawnSync('make', ['sign-first-party']);"]) assert.deepEqual(rules('tools/x.mjs', text), ['starts'], text);
    for (const text of ['tools/release/sign-apk.sh v1', 'cd x && bash "$root/tools/release/sign-release.sh" v1', 'exec node "$(pwd)/sign-apk.mjs"', 'make release-publish TAG=v1', 'true; make -C .. sign-first-party']) assert.deepEqual(rules('tools/x.sh', text), ['starts'], text);
    assert.deepEqual(rules('tools/x.mjs', "say('the owner runs make release-publish TAG=v1, or tools/release/sign-apk.sh v1');"), [], 'a message starts nothing');
  });

  it('uses the login of gh', () => {
    assert.deepEqual(rules('tools/x.sh', 'out=$(gh api repos/a/b)\n'), ['login']);
    assert.deepEqual(rules('tools/x.mjs', "spawnSync('gh', ['release', 'create']);\n"), ['login']);
    assert.deepEqual(rules('tools/x.mjs', "spawnSync('/opt/homebrew/bin/gh', ['release', 'create']);\n"), ['login']);
  });
  it('owner-run.mjs may ask gh for the name of its account, and nothing else', () => {
    const file = 'tools/release/owner-run.mjs';
    const NAME_ONLY = "spawnSync('gh', ['config', 'get', '-h', 'github.com', 'user'], { env });";
    const left = (more) => check({ [file]: `import './signing-command.mjs';\n${NAME_ONLY}${more}\n` }, { [file]: ENTRIES[file] }).map((f) => f.rule);
    assert.deepEqual(left(''), []);
    for (const call of [
      "spawnSync('gh', ['auth', 'status', '--show-token']);", "spawnSync('gh', ['auth', 'status', '-t']);", "spawnSync('gh', ['config', 'get', '-h', 'github.com', 'oauth_token']);", "spawnSync('gh', ['auth', 'token']);",
      "spawnSync('gh', ['api', 'user']);", "spawnSync('gh', args);", "spawnSync('gh', ['config', 'get', '-h', 'github.com', what]);", "spawnSync('gh', ['config', 'get', '-h', 'github.com', 'user', ...more]);", "execSync('gh auth status --show-token');", "execSync('gh api user');",
    ]) {
      assert.ok(left(`\n${call}`).includes('login'), call);
      assert.ok(left(` ${call}`).includes('login'), `on the same line: ${call}`);
    }
  });

  it('a variable of its own, a variable that is set or removed, and a comment are no read', () => {
    assert.deepEqual(rules('tools/x.sh', '# $GH_TOKEN\nKEY=a\necho "$KEY"\nfor token in a b; do echo "$token"; done\n'), []);
    assert.deepEqual(rules('tools/x.mjs', '// process.env.GH_TOKEN\n/* process.env.GH_TOKEN\n */\nprocess.env.GH_TOKEN = 1;\ndelete process.env.GH_TOKEN;\nconst p = process.env.PATH;\n'), []);
  });
  it('the line is that of the file, whatever comments stand before it', () => {
    assert.deepEqual(check({ 'tools/x.mjs': '// one\n/* two\n three */\nsend(process.env.GH_TOKEN);\n' }).map(say), ['tools/x.mjs:4  [variable] GH_TOKEN']);
  });
});

describe('what nobody may do, the release commands neither', TIMEOUT, () => {
  const publish = 'tools/release/release-publish.mjs';
  const never = {
    fixed: ["read(join(homedir(), 'golpo-keys', name));", "read('~/keys/a.p12');", 'read(`${process.env.HOME}/k/a.key`);', "read('/Volumes/GOLPO-KEYS/x');"],
    store: ["spawnSync('security', ['find-generic-password', '-w']);", "spawnSync('gh', ['auth', 'status', '--show-token']);", "spawnSync('gh', ['config', 'get', '-h', 'github.com', 'oauth_token']);", "spawnSync('gh', ['auth', 'token']);", "read(join(home, '.netrc'));", 'execSync("op read op://a/b");'],
    inline: ["run(apksigner, ['sign', '--ks-pass', 'pass:abc']);", 'execSync("keytool -list -storepass abc");', "const p = process.env.RELEASE_PASSWORD ?? 'abc';", "const { RELEASE_PASSWORD = 'abc' } = process.env;"],
  };
  for (const [rule, texts] of Object.entries(never)) {
    it(rule, () => {
      for (const text of texts) {
        assert.ok(rules('tools/x.mjs', text).includes(rule), text);
        assert.deepEqual(rules(publish, text), [rule], text);
        const lifted = check({ 'tools/x.mjs': text }, { 'tools/x.mjs': { rules: [rule, 'opens', 'login'], variables: ['RELEASE_PASSWORD'], why: 'x' } });
        assert.ok(lifted.some((f) => f.rule === rule) && lifted.some((f) => f.rule === 'entry'), text);
      }
    });
  }
  it('a private key or a keystore in a file, also in a test or a document', () => {
    const block = `-----BEGIN PRIVATE KEY-----\n${'TESTONLY'.repeat(8)}\n-----END PRIVATE KEY-----\n`; // invented; gitleaks:allow
    for (const file of ['docs/x.md', 'tools/x/test/a.test.mjs', 'app/lib/a.dart', publish]) assert.ok(rules(file, block).includes('held'), file);
    assert.deepEqual(rules('tools/release/x.p12', 'x'), ['held']);
    assert.deepEqual(rules('tools/x.mjs', "const begin = '-----BEGIN PRIVATE KEY-----';"), []);
  });
  it('the release commands may read what the owner names', () => {
    const text = "import { readKeyFile } from './sign-release.mjs';\nconst file = process.env.GOLPO_RELEASE_KEY;\ncreatePrivateKey(file);\n";
    for (const file of RELEASE_COMMANDS.filter((f) => f.endsWith('.mjs'))) assert.deepEqual(rules(file, text), []);
    assert.deepEqual(rules('tools/release/release-other.mjs', text), ['opens', 'starts', 'variable']);
  });
});

describe('a document', TIMEOUT, () => {
  it('names no secret variable, no secret of a workflow, no place and no key file', () => {
    for (const text of ['Set GOLPO_RELEASE_KEY first.', 'Set `GH_TOKEN`.', 'Use `secrets.ANDROID_KEY`.', 'It is in /Users/someone/k/a.p12.', 'Copy golpo-release.key.']) assert.deepEqual(rules('docs/x.md', text), ['document'], text);
    assert.deepEqual(rules('README.md', 'Only the owner has the keys and the token.'), []);
  });
  it("only the owner's two guides name the key files", () => {
    assert.deepEqual(rules('docs/releasing.md', 'golpo-release.key'), []);
    assert.deepEqual(rules('docs/releasing.md', '/Users/someone/golpo-release.key'), ['document']);
  });
});

describe('the list of exceptions', TIMEOUT, () => {
  const file = 'tools/x.mjs';
  const text = 'send(process.env.GH_TOKEN);';
  it('allows exactly the named variable or rule, of exactly that file', () => {
    assert.deepEqual(check({ [file]: text }, { [file]: { variables: ['GH_TOKEN'], why: 'x' } }), []);
    assert.equal(check({ [file]: `${text}\nsend(process.env.NPM_TOKEN);` }, { [file]: { variables: ['GH_TOKEN'], why: 'x' } }).length, 1);
    assert.equal(check({ [file]: text, 'tools/y.mjs': text }, { [file]: { variables: ['GH_TOKEN'], why: 'x' } }).length, 1);
  });
  it('an entry without a reason, or for something that is gone, is a finding', () => {
    assert.match(check({ [file]: text }, { [file]: { variables: ['GH_TOKEN'] } }).map(say).join(), /without a reason/);
    assert.match(check({ [file]: 'x();' }, { [file]: { variables: ['GH_TOKEN'], why: 'x' } }).map(say).join(), /does not need/);
  });
});

describe('the parts', TIMEOUT, () => {
  it('knows a secret by the words in its name', () => {
    for (const n of ['TOKEN', 'GH_TOKEN', 'npm_config__authToken', 'githubToken', 'KEYSTORE', 'GOLPO_RELEASE_KEY_FILE', 'KS_PASS']) assert.ok(isSecretName(n), n);
    for (const n of ['PATH', 'HOME', 'MONKEY', 'KEYBOARD', 'COMPASS', 'BYPASS', 'GOLPO_SIGN_DRY_RUN', 'TOKENIZER']) assert.ok(!isSecretName(n), n);
  });
  it('knows a script by its name or its first line, and leaves the code of the app out', () => {
    assert.deepEqual(['a.mjs', 'a.sh', 'Makefile', 'x/Makefile', 'docs/a.md', '.github/CODEOWNERS', 'app/lib/a.dart', 'tools/x/bin/a.dart'].map((f) => kindOf(f)), ['program', 'shell', 'make', 'make', 'document', 'workflow', null, 'program']);
    assert.equal(kindOf('tools/x', '#!/usr/bin/env node\n'), 'program');
  });
  it('a finding never holds the text of the line', () => {
    const value = 'invented-value-123';
    for (const f of scanFile('tools/x.sh', Buffer.from(`apksigner sign --ks-pass pass:${value}\necho "\${GH_TOKEN:-${value}}"\n`))) assert.ok(!say(f).includes(value));
  });
  it('without a git repository it walks the folder', () => {
    const dir = repository({ 'tools/x.sh': 'echo\n', 'node_modules/a/x.sh': 'echo "$TOKEN"\n' });
    assert.deepEqual(listFiles(dir), ['tools/x.sh']);
  });
});

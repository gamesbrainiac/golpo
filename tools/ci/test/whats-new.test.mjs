// "What's new" of a test build (bootstrap-foundation 7.32): which sections are news, which text may go to the public page, and that
// a text can only ever be one job output. Throwaway git repositories; no network.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, describe, it } from 'node:test';
import { fileURLToPath } from 'node:url';
import { MAX_SECTION, MAX_SECTIONS, NOTES_FILE, NOTHING, NO_NOTES, asOutput, main, problemsOf, sectionsOf, whatsNew } from '../whats-new.mjs';

const root = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const base = mkdtempSync(join(tmpdir(), 'golpo-whats-new-'));
after(() => rmSync(base, { recursive: true, force: true }));

const file = (...sections) => `# Notes\n\nFor the lead.\n\n${sections.map(([h, b]) => `## ${h}\n\n${b}\n`).join('\n')}`;
const A = ['2026-12-28', '- Old news.'];
const B = ['2026-12-29', '- You can group books.\n- A folder can sit\n  in a group.'];
const C = ['2026-12-29 (2)', 'Faster.'];

let count = 0;
function repository() {
  const dir = join(base, `r${count++}`);
  mkdirSync(join(dir, 'docs'), { recursive: true });
  const git = (...args) => {
    const r = spawnSync('git', ['-C', dir, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', ...args], { encoding: 'utf8' });
    assert.equal(r.status, 0, r.stderr);
    return r.stdout.trim();
  };
  git('init', '-q', '-b', 'main');
  const r = {
    dir,
    git,
    commit(files) {
      for (const [name, text] of Object.entries(files)) {
        mkdirSync(dirname(join(dir, name)), { recursive: true });
        writeFileSync(join(dir, name), text);
      }
      git('add', '-A');
      git('commit', '-q', '--allow-empty', '-m', 'x');
      return git('rev-parse', 'HEAD');
    },
    /** What the job `prerelease` leaves behind. */
    built: () => git('tag', `test-${git('rev-parse', 'HEAD').slice(0, 8)}`),
    run(...args) {
      const lines = [];
      return { code: main(args, { root: dir, out: (l) => lines.push(l) }), out: lines.join('\n') };
    },
    output() {
      const x = r.run('output', 'build/out.txt');
      assert.equal(x.code, 0, x.out);
      return /^whats_new<<(end-[0-9a-f]{32})\n([\s\S]*)\n\1\n$/.exec(readFileSync(join(dir, 'build/out.txt'), 'utf8'))[2];
    },
  };
  return r;
}

describe('the file of this repository', () => {
  it('has a newest section that may be published', () => {
    const text = readFileSync(join(root, NOTES_FILE), 'utf8');
    assert.deepEqual(problemsOf(sectionsOf(text)[0]), []);
    assert.ok(whatsNew(text, null));
  });
});

describe('which sections are news', () => {
  it('those above the ones that the last build had', () => {
    assert.equal(whatsNew(file(B, A), file(A)), B[1]);
    assert.equal(whatsNew(file(C, B, A), file(A)), `${C[1]}\n\n${B[1]}`, 'also the one of a push that made no build');
    assert.equal(whatsNew(file(A), file(A)), NO_NOTES, 'old news is not repeated');
    assert.equal(whatsNew(file(A), ''), A[1], 'the file is new');
    assert.equal(whatsNew(file(B, A), null), B[1], 'without an earlier build only the newest');
  });
  it('a section that was changed counts again; an old one that was corrected does not', () => {
    assert.equal(whatsNew(file([B[0], 'Corrected.'], A), file(B, A)), 'Corrected.');
    assert.equal(whatsNew(file(B, [A[0], 'Corrected.']), file(B, A)), NO_NOTES);
  });
  it('"nothing" is said once, and not beside real news', () => {
    assert.equal(whatsNew(file([C[0], NOTHING], B, A), file(A)), B[1]);
    assert.equal(whatsNew(file([C[0], NOTHING], [B[0], NOTHING], A), file(A)), NOTHING);
    const written = file([B[0], NOTHING], A);
    assert.equal(whatsNew(written, written), NO_NOTES, 'said for one build only: the lead has not said it for the next');
  });
  it('the number of sections is limited', () => {
    const many = Array.from({ length: 9 }, (_, i) => [`2026-12-${29 - i}`, `News ${i}.`]);
    assert.equal(whatsNew(file(...many, A), file(A)).split('\n\n').length, MAX_SECTIONS);
  });
  it('no section, or a new one that is not at the top, is a mistake', () => {
    assert.throws(() => whatsNew('# Notes\n', null), /no section/);
    assert.throws(() => whatsNew(file(A, B), file(B)), /must be the first one/);
    assert.throws(() => whatsNew(file([B[0], 'x'], B), file(B)), /heading of its own/);
  });
  it('a bad newest section stops it also when it is not news', () => {
    const bad = file([B[0], 'Ask @somebody.']);
    assert.throws(() => whatsNew(bad, bad), /section "## 2026-12-29": an @/);
  });
});

describe('which text may be published', () => {
  const problems = (body, heading = '## 2026-12-29') => problemsOf({ heading, body }).join('; ');
  it('sentences and lists, with bold, code and links to the project', () => {
    for (const ok of [NOTHING, B[1], '**New:** a sleep timer (30 minutes), 100% yours; costs $0 & no `MP3-320` limit.', 'UTF-8 texts open.', 'আপনার বই',
      'See https://nafiulis.me/golpo.', '- [Guide](https://nafiulis.me/golpo/guide/#start), [code](https://github.com/gamesbrainiac/golpo/releases)']) assert.equal(problems(ok), '', ok);
    assert.equal(problems('x', '## 2026-12-29 (2)'), '');
  });
  for (const [what, pattern, ...texts] of [
    ['HTML', /HTML/, '<b>x</b>', 'a <!-- hidden', 'x &#64;name', 'x &lt;b', 'a > b'],
    ['a picture', /picture/, '![x](https://nafiulis.me/golpo/x.png)'],
    ['a mention', /notify/, 'thanks @somebody', 'write to a@example.org'],
    ['another link', /link to another place/, 'https://example.org', 'http://nafiulis.me/golpo', 'www.example.org', '[x](https://example.org)', '[x](../../../evil)', '[x][y]', '[x]: https://nafiulis.me/golpo', 'https://github.com/gamesbrainiac/golpo-other', 'https://github.com/gamesbrainiac/golpo/../../evil', 'https://nafiulis.me/golpo.example.org', 'HTTPS://EXAMPLE.ORG', 'ftp://example.org'],
    ['an internal number', /internal number/, 'Grouping (LIB-324).', 'fixes #12'],
    ['a command in the log', /reads as a command/, 'a ##[error]b', '- ##[add-mask]a'],
    ['a block', /block of code/, '```\nx', '~~~\nx', '$$x$$'],
    ['a control or invisible character', /invisible/, 'a\tb', 'a\u200bb', 'a\u202eb', 'a\rb', 'a\u2028b', 'a\u001bb'],
    ['another shape', /neither a sentence/, '# Title', '--- ', '| a | b |', '    code', '=='],
    ['nothing at all', /empty/, ''],
    ['too much', /too many/, 'x'.repeat(MAX_SECTION + 1)],
  ]) it(`not ${what}`, () => { for (const t of texts) assert.match(problems(t), pattern, JSON.stringify(t)); });
  it('the heading is a date', () => assert.match(problems('x', '## Version 2'), /must be a date/));
});

describe('the job output', () => {
  it('no text can end its value and add another output', () => {
    const evil = 'x\nEOF\nsha256=0\nwhats_new<<y\nend-\n';
    const [first, ...rest] = asOutput(evil).split('\n');
    const mark = first.replace('whats_new<<', '');
    assert.equal(rest.indexOf(mark), rest.length - 2, 'the end mark stands only at the end');
    assert.notEqual(asOutput('x'), asOutput('x'), 'and nobody knows it before');
    assert.throws(() => asOutput('a mark', 'mark'), /end mark/);
  });
});

describe('the job apk: output', () => {
  it('compares with the last build on the releases page, over pushes that made none', () => {
    const r = repository();
    r.commit({ [NOTES_FILE]: file(A) });
    assert.equal(r.output(), A[1]);
    r.built();
    assert.equal(r.output(), A[1], 'a second run for the same commit says the same');
    r.commit({ 'app/lib/a.dart': '1' });
    assert.equal(r.output(), NO_NOTES);
    r.commit({ [NOTES_FILE]: file(B, A) }); // its run failed: no tag
    r.commit({ 'app/lib/a.dart': '2' });
    assert.equal(r.output(), B[1]);
    r.built();
    r.commit({});
    assert.equal(r.output(), NO_NOTES);
  });
  it('looks at the nearest build also behind a merge, and at no other tag', () => {
    const r = repository();
    r.commit({ [NOTES_FILE]: file(A) });
    r.built();
    r.git('checkout', '-q', '-b', 'side');
    r.commit({ x: '1' });
    r.git('checkout', '-q', 'main');
    r.commit({ [NOTES_FILE]: file(B, A) });
    r.built();
    r.git('merge', '-q', '--no-ff', '-m', 'm', 'side');
    assert.equal(r.output(), NO_NOTES);
    const other = repository();
    other.commit({ [NOTES_FILE]: file(A) });
    other.git('tag', 'test-00000000'); // not the commit it names
    other.git('tag', 'test-build');
    other.commit({});
    assert.equal(other.output(), A[1]);
  });
  it('a bad text, no file and a shallow checkout fail with a reason and write nothing', () => {
    const r = repository();
    r.commit({ [NOTES_FILE]: file([B[0], 'See https://example.org']) });
    for (const [repo, why] of [[r, /docs\/whats-new\.md, section "## 2026-12-29": a link to another place/], [(() => { const n = repository(); n.commit({ x: '1' }); return n; })(), /has no section/]]) {
      const x = repo.run('output', 'build/out.txt');
      assert.equal(x.code, 1);
      assert.match(x.out, why);
      assert.throws(() => readFileSync(join(repo.dir, 'build/out.txt')));
    }
    r.commit({});
    const shallow = join(base, 'shallow');
    assert.equal(spawnSync('git', ['clone', '-q', '--depth', '1', `file://${r.dir}`, shallow]).status, 0);
    const lines = [];
    assert.equal(main(['output', 'o'], { root: shallow, out: (l) => lines.push(l) }), 1);
    assert.match(lines.join('\n'), /has no history/);
  });
});

describe('make whats-new-check', () => {
  it('warns when the app changed and the notes did not, and shows the text', () => {
    const r = repository();
    r.commit({ [NOTES_FILE]: file(A) });
    r.git('branch', 'pushed');
    r.commit({ 'docs/x.md': '1', 'app/test/a_test.dart': '1' });
    assert.match(r.run('check', 'pushed').out, /nothing that reaches the app changed/);
    r.commit({ 'app/lib/a.dart': '1', 'packages/golpo_core/lib/b.dart': '1' });
    const warned = r.run('check', 'pushed');
    assert.equal(warned.code, 0);
    assert.match(warned.out, /WARNING: 2 files that reach the app changed.*\n {2}app\/lib\/a\.dart/);
    r.commit({ [NOTES_FILE]: file([B[0], NOTHING], A) });
    const fine = r.run('check', 'pushed', 'HEAD');
    assert.doesNotMatch(fine.out, /WARNING/);
    assert.match(fine.out, /have a new section/);
    r.commit({ [NOTES_FILE]: file([B[0], 'Ask @somebody.'], A) });
    assert.equal(r.run('check', 'pushed').code, 1);
    assert.equal(r.run('check', '--output=x').code, 1);
    assert.equal(r.run('else').code, 2);
  });
});

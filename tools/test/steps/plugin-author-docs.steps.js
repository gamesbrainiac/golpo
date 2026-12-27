import { Given, When, Then } from '@cucumber/cucumber';
import { cpSync, existsSync, mkdirSync, readFileSync, readdirSync, statSync, symlinkSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import assert from 'node:assert/strict';
import {
  CAPABILITY_GUIDES,
  CASES,
  DOCS_SRC,
  EXAMPLE_DIRS,
  GENERATED,
  PAGES,
  REQUIRED_SECTIONS,
  SCRIPTS,
  ad,
  cli,
  expectFailure,
  expectOk,
  fencedBlocks,
  frontMatter,
  listMarkdown,
  prose,
  readPage,
  repoRoot,
  runScript,
  scratchRepo,
  sdkDir,
  sections,
  tableRows,
  text,
  validationCodes,
  writePage,
} from '../support/author-docs.js';
import { OFFLINE_ENV, baseManifest, sdk, sdkImportName } from '../support/sdk.js';

// Steps of the @plugin-author-docs scenarios (task REF-701). Every step really runs the docs build
// and its checks (see ../support/author-docs.js for the documentation layout, the npm commands and
// the flags they take). With no docs/plugins/ they fail with "documentation source not found" or
// "docs command not found", which is why the scenarios are deferred (@wip @REF-7xx) until the docs
// tasks make them pass (REF-725 and REF-728 remove the tags). Patterns are regular expressions
// because several texts hold quotes, backticks and slashes.

const INCLUDE_RE = /<!--\s*include:\s*([^\s>]+)\s*-->/g;
const LINK_RE = /\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)/g;
const flat = (s) => s.replace(/\s+/g, ' ');
const docsArgs = (docs) => ['--docs', docs];

// ---------------------------------------------------------------- shared setup

Given(/^the plugin author documentation source$/, function () {
  ad(this);
  readPage('README.md', { task: 'REF-702' });
});

function pageGiven(re, rel, task) {
  Given(re, function () {
    ad(this).page = readPage(rel, { task });
    ad(this).pageRel = rel;
  });
}

pageGiven(/^the getting-started tutorial$/, PAGES.tutorial, 'REF-704');
pageGiven(/^the account guide$/, PAGES.guide('account'), 'REF-707');
pageGiven(/^the source guide$/, PAGES.guide('source'), 'REF-706');
pageGiven(/^the texts guide$/, PAGES.guide('texts'), 'REF-710');
pageGiven(/^the combined-capabilities guide$/, PAGES.combined, 'REF-711');
pageGiven(/^the limits and trust levels reference$/, PAGES.limits, 'REF-716');
pageGiven(/^the security and sandbox guidance$/, PAGES.security, 'REF-717');
pageGiven(/^the publishing guide$/, PAGES.publishing, 'REF-718');
pageGiven(/^the troubleshooting page$/, PAGES.troubleshooting, 'REF-719');

// The guides land one at a time (REF-705 to REF-710), so this step needs only the guides that exist; the steps that
// judge a guide read it themselves and fail naming the task that writes it when it is missing.
Given(/^the six capability guides$/, function () {
  assert.equal(CAPABILITY_GUIDES.length, 6, 'there are six capability guides');
  for (const cap of CAPABILITY_GUIDES) {
    if (existsSync(join(DOCS_SRC, PAGES.guide(cap)))) readPage(PAGES.guide(cap), { task: 'the guide tasks REF-705 to REF-710' });
  }
});

Given(/^the generated reference pages$/, function () {
  for (const { page } of GENERATED) readPage(page, { task: 'the generator tasks REF-712 to REF-716' });
});

Given(/^the built documentation$/, function () {
  // The default output folder (git-ignored), which the SDK package ships.
  const s = ad(this);
  const r = runScript(this, SCRIPTS.build, [], { task: 'REF-702' });
  expectOk(r, 'docs build');
  s.dist = join(sdkDir, 'docs-dist');
  assert.ok(existsSync(join(s.dist, 'index.html')), `${s.dist}/index.html was not produced`);
});

// ---------------------------------------------------------------- source tree and static site

When(/^a reader opens "([^"]+)" in a repository viewer$/, function (path) {
  const s = ad(this);
  const file = join(repoRoot, path);
  if (!existsSync(file)) throw new Error(`docs page not found: ${file} does not exist (REF-702 scaffolds it)`);
  s.readme = { file, source: readFileSync(file, 'utf8') };
});

Then(/^it lists every guide and reference page with working relative links$/, function () {
  const { file, source } = ad(this).readme;
  const targets = [...source.matchAll(LINK_RE)].map((m) => m[1]).filter((t) => !/^([a-z][a-z0-9+.-]*:|#)/i.test(t));
  const resolved = new Set();
  for (const target of targets) {
    const path = resolve(dirname(file), target.split('#')[0]);
    assert.ok(existsSync(path), `README link ${target} does not resolve to a file`);
    resolved.add(path);
  }
  const pages = listMarkdown(DOCS_SRC).filter((p) => /\/(guides|reference)\//.test(p));
  assert.ok(pages.length > 0, 'no guide or reference page exists under docs/plugins/guides or docs/plugins/reference');
  for (const page of pages) assert.ok(resolved.has(page), `README does not link ${page.slice(DOCS_SRC.length + 1)}`);
});

When(/^the docs build command runs in a clean checkout$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  s.out = join(repo.dir, 'site');
  runScript(this, SCRIPTS.build, [...docsArgs(repo.docs), '--out', s.out], { task: 'REF-702' });
});

Then(/^a folder of static HTML is produced and the build exits successfully$/, function () {
  const s = ad(this);
  expectOk(s.last, 'docs build');
  assert.ok(existsSync(join(s.out, 'index.html')), 'the build produced no index.html');
  for (const page of listMarkdown(s.repo.docs)) {
    const html = join(s.out, page.slice(s.repo.docs.length + 1).replace(/\.md$/, '.html'));
    assert.ok(existsSync(html), `no HTML for ${page.slice(s.repo.docs.length + 1)} (expected ${html})`);
    assert.match(readFileSync(html, 'utf8'), /<html[\s>]/i, `${html} is not an HTML page`);
  }
});

When(/^a page includes the sample file "([^"]+)" that does not exist$/, function (path) {
  const s = ad(this);
  const repo = scratchRepo(this);
  s.missing = path;
  s.badPage = 'guides/broken-include.md';
  assert.ok(!existsSync(join(repo.docs, path)), `${path} must not exist for this scenario`);
  writePage(repo.docs, s.badPage, `# Broken include\n\n<!-- include: ../${path} -->\n`);
  runScript(this, SCRIPTS.build, [...docsArgs(repo.docs), '--out', join(repo.dir, 'site')], { task: 'REF-702' });
});

Then(/^the build fails naming the page and the missing file$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'docs build');
  assert.ok(text(s.last).includes('broken-include.md'), `the output does not name the page:\n${text(s.last)}`);
  assert.ok(text(s.last).includes(s.missing), `the output does not name the missing file ${s.missing}:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- getting-started tutorial

const OUTPUT_INFO = /^text\s+output\b/;

When(/^CI executes the tutorial's commands in a clean directory$/, function () {
  const s = ad(this);
  const { meta } = frontMatter(s.page);
  assert.ok(meta.targets, 'the tutorial front matter has no targets');
  const commands = fencedBlocks(s.page).filter((b) => /^(sh|bash|shell)\s+run\b/.test(b.info)).map((b) => b.code).join('\n');
  for (const needed of ['golpo-plugin init', 'golpo-plugin build', 'golpo-plugin keygen', 'golpo-plugin pack', 'golpo-plugin sign', 'golpo-plugin verify']) {
    assert.ok(commands.includes(needed), `the tutorial has no runnable "${needed}" command`);
  }
  const repo = scratchRepo(this);
  s.work = join(repo.dir, 'work');
  mkdirSync(s.work, { recursive: true });
  runScript(this, SCRIPTS.tutorial, [...docsArgs(repo.docs), '--workdir', s.work], { env: OFFLINE_ENV, task: 'REF-704' });
});

const findFiles = (dir, re, out = []) => {
  for (const name of readdirSync(dir)) {
    if (name === 'node_modules') continue;
    const p = join(dir, name);
    if (statSync(p).isDirectory()) findFiles(p, re, out);
    else if (re.test(name)) out.push(p);
  }
  return out;
};

Then(/^each command succeeds and the resulting package passes `golpo-plugin verify`$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the tutorial run');
  const packages = findFiles(s.work, /\.golpo$/);
  assert.ok(packages.length > 0, `the tutorial produced no .golpo package under ${s.work}`);
  for (const pkg of packages) {
    const r = cli(['verify', pkg]);
    assert.equal(r.code, 0, `golpo-plugin verify ${pkg}:\n${text(r)}`);
  }
});

When(/^a command's real output no longer matches the output shown in the tutorial$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  const source = readPage(PAGES.tutorial, { docsDir: repo.docs, task: 'REF-704' });
  const block = fencedBlocks(source).find((b) => OUTPUT_INFO.test(b.info));
  assert.ok(block, 'the tutorial shows no expected output (a ```text output block)');
  const stale = source.replace(block.code, `${block.code}\nthis line is never printed by the real command`);
  assert.notEqual(stale, source);
  writeFileSync(join(repo.docs, PAGES.tutorial), stale);
  const work = join(repo.dir, 'work');
  mkdirSync(work, { recursive: true });
  runScript(this, SCRIPTS.tutorial, [...docsArgs(repo.docs), '--workdir', work], { env: OFFLINE_ENV, task: 'REF-704' });
});

Then(/^the tutorial check fails naming the step$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the tutorial check');
  assert.match(text(s.last), /step\s*#?\d+/i, `the output does not name the step:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- capability guide structure

const headingsOf = (source) => sections(source).map((x) => x.title);

When(/^the structure check runs over the six capability guides$/, function () {
  runScript(this, SCRIPTS.samples, [...docsArgs(DOCS_SRC), '--only', 'structure'], { task: 'REF-705' });
});

Then(/^each has all six required sections and the check passes$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the structure check');
  for (const cap of CAPABILITY_GUIDES) {
    const titles = headingsOf(readPage(PAGES.guide(cap)));
    for (const { name, pattern } of REQUIRED_SECTIONS) {
      assert.ok(titles.some((t) => pattern.test(t)), `the ${cap} guide has no "${name}" section; it has: ${titles.join(' | ')}`);
    }
    assert.ok(text(s.last).includes(cap), `the structure check output does not mention the ${cap} guide`);
  }
});

When(/^a guide has no common-mistakes section$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  const rel = PAGES.guide('search');
  const source = readPage(rel, { docsDir: repo.docs, task: 'REF-705' });
  const mistakes = /^##\s+common mistakes[^\n]*\n[\s\S]*?(?=^##\s|(?![\s\S]))/im;
  assert.match(source, mistakes, 'the search guide has no common mistakes section to remove');
  writeFileSync(join(repo.docs, rel), source.replace(mistakes, ''));
  runScript(this, SCRIPTS.samples, [...docsArgs(repo.docs), '--only', 'structure', 'guides/search'], { task: 'REF-705' });
  s.guide = 'search';
});

Then(/^the structure check fails naming the guide and the section$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the structure check');
  assert.ok(text(s.last).includes(s.guide), `the output does not name the ${s.guide} guide:\n${text(s.last)}`);
  assert.match(text(s.last), /common mistakes/i, `the output does not name the missing section:\n${text(s.last)}`);
});

When(/^an author copies a guide's worked example into a new project and runs build and test$/, function () {
  const s = ad(this);
  s.examples = [];
  sdk(this);
  for (const cap of CAPABILITY_GUIDES) {
    const src = join(repoRoot, EXAMPLE_DIRS[cap]);
    if (!existsSync(join(src, 'manifest.json'))) {
      throw new Error(`worked example not found: ${src}/manifest.json does not exist (the ${cap} guide task writes it)`);
    }
    const project = join(this.repoDir, `example-${cap}`);
    cpSync(src, project, { recursive: true, filter: (p) => !/(^|\/)(node_modules|dist)(\/|$)/.test(p.slice(src.length)) });
    const link = join(project, 'node_modules', sdkImportName());
    mkdirSync(dirname(link), { recursive: true });
    if (!existsSync(link)) symlinkSync(sdkDir, link);
    s.examples.push({ cap, build: cli(['build', project]), test: cli(['test', project]) });
  }
});

Then(/^the plugin builds, passes its tests and passes the capability's conformance checks$/, function () {
  for (const { cap, build, test } of ad(this).examples) {
    assert.equal(build.code, 0, `the ${cap} example failed to build:\n${text(build)}`);
    assert.equal(test.code, 0, `the ${cap} example failed golpo-plugin test:\n${text(test)}`);
    assert.match(text(test), /conformance/i, `golpo-plugin test ran no conformance checks for the ${cap} example:\n${text(test)}`);
  }
});

// ---------------------------------------------------------------- account guide

const sectionOrPage = (source, titlePattern) => {
  const hit = sections(source).find((x) => titlePattern.test(x.title));
  return flat(hit ? hit.body : source);
};

When(/^a reader looks up how to charge credits$/, function () {
  const s = ad(this);
  s.found = sectionOrPage(s.page, /credit|charge|acquire|confirm/i);
});

Then(/^the guide states that the host shows the confirmation and that money purchases are unsupported$/, function () {
  const { found } = ad(this);
  assert.match(found, /\bhost\b[^.]*\b(shows?|displays?|presents?|asks?)\b[^.]*\bconfirm/i, 'the guide does not say the host shows the confirmation');
  assert.match(
    found,
    /money (purchase|payment)s?[^.]*\b(unsupported|not supported|not available)\b|\b(no|not|never)\b[^.]*money (purchase|payment)s?/i,
    'the guide does not say money purchases are unsupported',
  );
});

When(/^a reader looks up which redirect address to register with a store$/, function () {
  const s = ad(this);
  s.found = sectionOrPage(s.page, /callback|redirect|sign-?in/i);
});

Then(/^the guide shows `host\.auth\.callbackUrl` and both flavour forms of the address$/, function () {
  const { found } = ad(this);
  assert.ok(found.includes('host.auth.callbackUrl'), 'the guide does not show host.auth.callbackUrl');
  assert.ok(found.includes('golpo-plugin://callback/'), 'the store flavour form golpo-plugin://callback/<plugin id> is missing');
  assert.ok(found.includes('golpo-open-plugin://callback/'), 'the open flavour form golpo-open-plugin://callback/<plugin id> is missing');
});

/** Runs the tests of a guide's worked example through the docs test command, verbosely. */
function runGuideTests(world, guide) {
  runScript(world, SCRIPTS.samples, [...docsArgs(DOCS_SRC), `guides/${guide}`, '--verbose'], { task: 'the guide task' });
}

When(/^the harness runs the guide's refresh example with an expired token fixture$/, function () {
  const fixtures = join(repoRoot, EXAMPLE_DIRS.account);
  assert.ok(existsSync(fixtures), `worked example not found: ${fixtures} does not exist (REF-707 writes it)`);
  assert.ok(findFiles(fixtures, /expired/i).length > 0 || readdirSync(fixtures).includes('fixtures'), 'the account example has no expired-token fixture');
  runGuideTests(this, 'account');
});

Then(/^the plugin refreshes once and the rotated token is stored before use$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the account guide tests');
  const line = text(s.last).split('\n').find((l) => CASES.refreshTest.test(l));
  assert.ok(line, `no passed test about refreshing an expired token in:\n${text(s.last)}`);
  assert.doesNotMatch(line, /fail|not ok|✗|×/i, `the refresh example failed: ${line}`);
});

// ---------------------------------------------------------------- source guide

When(/^a reader looks up what happens when a download URL expires$/, function () {
  const s = ad(this);
  s.found = sectionOrPage(s.page, /expir|renew/i);
});

Then(/^the guide explains `expiresAt` and that the host asks the plugin for a fresh descriptor$/, function () {
  const { found } = ad(this);
  assert.ok(found.includes('expiresAt'), 'the guide does not explain expiresAt');
  assert.match(found, /\bhost\b[^.]*\b(asks?|requests?|calls?)\b[^.]*\b(fresh|new|renewed)\b[^.]*\bdescriptor/i, 'the guide does not say the host asks the plugin for a fresh descriptor');
});

When(/^the harness runs the guide's `contentKey` example$/, function () {
  runGuideTests(this, 'source');
});

Then(/^the returned descriptor passes the source conformance checks$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the source guide tests');
  const out = text(s.last);
  const line = out.split('\n').find((l) => CASES.contentKeyTest.test(l));
  assert.ok(line, `no contentKey example test in:\n${out}`);
  assert.doesNotMatch(line, /fail|not ok|✗|×/i, `the contentKey example failed: ${line}`);
  assert.match(out, /source[^\n]*conformance|conformance[^\n]*source/i, `the source conformance checks did not run:\n${out}`);
});

// ---------------------------------------------------------------- texts and combined guides (included, not copied)

/** Files a page includes (resolved relative to the page) and the fenced code it holds. */
function includesOf(world, rel, task) {
  const source = readPage(rel, { task });
  const files = [...source.matchAll(INCLUDE_RE)].map((m) => resolve(DOCS_SRC, dirname(rel), m[1]));
  return { source, files, fenced: fencedBlocks(source).map((b) => b.code).join('\n') };
}

function assertIncludedNotCopied(world, rel, pluginDir, task) {
  const { files, fenced } = includesOf(world, rel, task);
  const plugin = join(repoRoot, pluginDir);
  assert.ok(existsSync(plugin), `${plugin} does not exist (the plugin task creates it)`);
  const own = files.filter((f) => f.startsWith(`${plugin}/`));
  assert.ok(own.length > 0, `${rel} includes nothing from ${pluginDir}; it includes: ${files.join(', ') || 'nothing'}`);
  for (const file of own) {
    assert.ok(existsSync(file), `${rel} includes ${file}, which does not exist`);
    for (const line of readFileSync(file, 'utf8').split('\n').map((l) => l.trim()).filter((l) => l.length >= 30)) {
      assert.ok(!fenced.includes(line), `${rel} copies a line of ${file} instead of including it: ${line}`);
    }
  }
}

When(/^the structure check reads the texts guide$/, function () {
  runScript(this, SCRIPTS.samples, [...docsArgs(DOCS_SRC), '--only', 'structure', 'guides/texts'], { task: 'REF-705' });
});

Then(/^its worked example is the source of `plugins\/org\.golpo\.gutenberg`, included from the repository and not copied$/, function () {
  expectOk(ad(this).last, 'the structure check');
  assertIncludedNotCopied(this, PAGES.guide('texts'), 'plugins/org.golpo.gutenberg', 'REF-710');
});

When(/^a reader looks up what to do when a requested format is not offered$/, function () {
  const s = ad(this);
  s.found = sectionOrPage(s.page, /error|format/i);
});

Then(/^the guide names the host error code to throw$/, function () {
  const { found } = ad(this);
  assert.match(found, /format/i);
  assert.ok(found.includes('`not-entitled`'), 'the guide does not name the `not-entitled` code for a format the text does not have');
  assert.ok(found.includes('`not-found`'), 'the guide does not name the reason `not-found`');
});

When(/^the structure check reads the combined guide$/, function () {
  runScript(this, SCRIPTS.samples, [...docsArgs(DOCS_SRC), '--only', 'structure', 'guides/combined'], { task: 'REF-705' });
});

Then(/^its code is included from `plugins\/org\.golpo\.mockstore` and not copied$/, function () {
  expectOk(ad(this).last, 'the structure check');
  assertIncludedNotCopied(this, PAGES.combined, 'plugins/org.golpo.mockstore', 'REF-711');
});

When(/^the guide's commands are run against recorded fixtures$/, function () {
  assert.match(ad(this).page, /fixtures?/i, 'the combined guide never mentions fixtures');
  runScript(this, SCRIPTS.samples, [...docsArgs(DOCS_SRC), 'guides/combined'], { env: OFFLINE_ENV, task: 'REF-711' });
});

Then(/^they pass without a running mock store or network access$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the combined guide walkthrough');
  assert.doesNotMatch(text(s.last), /ECONNREFUSED|ENOTFOUND|EAI_AGAIN/, `the walkthrough tried to use the network:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- generated reference pages

When(/^the manifest generator runs$/, function () {
  const repo = scratchRepo(this);
  runScript(this, SCRIPTS.genManifest, docsArgs(repo.docs), { task: 'REF-712' });
});

Then(/^every manifest field appears with its type, whether it is required, its limits and its description$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the manifest generator');
  const rows = tableRows(readPage(PAGES.manifest, { docsDir: s.repo.docs, task: 'REF-712' }));
  const header = rows.find((r) => /type/i.test(r.join(' ')) && /required/i.test(r.join(' ')));
  assert.ok(header, 'no table has Type and Required columns');
  for (const column of [/type/i, /required/i, /limit/i, /description/i]) assert.ok(header.some((c) => column.test(c)), `the table has no ${column} column: ${header.join(' | ')}`);
  for (const field of CASES.manifestFields) {
    const row = rows.find((r) => r[0].replace(/`/g, '') === field);
    assert.ok(row, `the manifest reference has no row for ${field}`);
    assert.ok(row.filter((c) => c !== '').length >= 3, `the row of ${field} is incomplete: ${row.join(' | ')}`);
    assert.match(row.join(' '), /\b(yes|no|required|optional)\b/i, `the row of ${field} does not say whether it is required`);
  }
});

When(/^a generated page is edited by hand$/, function () {
  const repo = scratchRepo(this);
  for (const { page } of GENERATED) {
    const source = readPage(page, { docsDir: repo.docs, task: 'the generator tasks REF-712 to REF-716' });
    writeFileSync(join(repo.docs, page), `${source}\nA hand edit that the generator never wrote.\n`);
  }
});

Then(/^the drift check fails$/, function () {
  const s = ad(this);
  for (const { page, script } of GENERATED) {
    const r = runScript(this, script, [...docsArgs(s.repo.docs), '--check'], { task: 'the generator tasks REF-712 to REF-716' });
    expectFailure(r, `${script} --check`);
    assert.ok(text(r).includes(page.split('/').pop()), `${script} --check does not name ${page}:\n${text(r)}`);
  }
});

When(/^the error code generator runs$/, function () {
  const repo = scratchRepo(this);
  runScript(this, SCRIPTS.genErrors, docsArgs(repo.docs), { task: 'REF-715' });
});

Then(/^each code and each validation error code appears with its meaning and the host behaviour it triggers$/, async function () {
  const s = ad(this);
  expectOk(s.last, 'the error code generator');
  const rows = tableRows(readPage(PAGES.errors, { docsDir: s.repo.docs, task: 'REF-715' }));
  for (const code of [...CASES.hostErrorCodes, ...(await validationCodes())]) {
    const row = rows.find((r) => r[0].replace(/`/g, '') === code);
    assert.ok(row, `the error reference has no row for ${code}`);
    assert.ok(row.filter((c) => c !== '').length >= 3, `the row of ${code} lacks its meaning or host behaviour: ${row.join(' | ')}`);
  }
});

// ---------------------------------------------------------------- limits, permissions and trust levels

When(/^a limit changes in `limits\.json`$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this, { copy: ['policy'] });
  const check = () => runScript(this, SCRIPTS.genLimits, [...docsArgs(repo.docs), '--check'], { task: 'REF-716' });
  expectOk(check(), 'the drift check before the change');
  s.before = readPage(PAGES.limits, { docsDir: repo.docs, task: 'REF-716' });
  const file = join(repo.dir, 'packages/plugin_sdk/policy/limits.json');
  const limits = JSON.parse(readFileSync(file, 'utf8'));
  const [group, key, value] = CASES.changedLimit;
  assert.notEqual(limits.limits[group][key], value, 'the changed value must differ from the current one');
  limits.limits[group][key] = value;
  writeFileSync(file, `${JSON.stringify(limits, null, 2)}\n`);
  s.limit = { group, key, value };
});

Then(/^regeneration changes the page and the drift check fails until the new page is committed$/, function () {
  const s = ad(this);
  const docsArg = docsArgs(s.repo.docs);
  expectFailure(runScript(this, SCRIPTS.genLimits, [...docsArg, '--check'], { task: 'REF-716' }), 'the drift check after the change');
  expectOk(runScript(this, SCRIPTS.genLimits, docsArg, { task: 'REF-716' }), 'regeneration');
  const after = readPage(PAGES.limits, { docsDir: s.repo.docs, task: 'REF-716' });
  assert.notEqual(after, s.before, 'regeneration did not change the page');
  assert.match(after, new RegExp(`${s.limit.value}|${String(s.limit.value).replace(/(\d)(\d{3})$/, '$1,$2')}|${s.limit.value / 1000}`), 'the new value is not on the page');
  expectOk(runScript(this, SCRIPTS.genLimits, [...docsArg, '--check'], { task: 'REF-716' }), 'the drift check after committing the new page');
});

When(/^a reader opens the page$/, function () {
  ad(this).found = flat(ad(this).page);
});

Then(/^it lists the two v1 trust levels, first-party and unverified, with how a plugin obtains each and what the user sees at install and at sign-in$/, function () {
  const { found } = ad(this);
  assert.match(found, /\btwo\b[^.]*trust levels?/i, 'the page does not say there are two trust levels in v1');
  assert.match(found, /first-party[^.]*\b(signed|key)\b/i, 'the page does not say how a plugin becomes first-party');
  assert.match(found, /unverified[^.]*\b(unsigned|not signed|other key|any other)\b|\b(unsigned|not signed|other key)\b[^.]*unverified/i, 'the page does not say how a plugin is unverified');
  assert.match(found, /\binstall/i, 'the page does not say what the user sees at install');
  assert.match(found, /sign-?in[^.]*\b(warning|warns?)\b|\b(warning|warns?)\b[^.]*sign-?in/i, 'the page does not say what the user sees at sign-in');
});

// ---------------------------------------------------------------- security and sandbox

When(/^the sandbox page is checked$/, function () {
  runScript(this, SCRIPTS.samples, [...docsArgs(DOCS_SRC), 'guides/security'], { task: 'REF-717' });
});

Then(/^every forbidden capability lists a reason and an alternative$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the security guide check');
  const rows = tableRows(s.page);
  const header = rows.find((r) => /reason/i.test(r.join(' ')) && /alternative|instead/i.test(r.join(' ')));
  assert.ok(header, 'the page has no table with Reason and Alternative (or Instead) columns');
  for (const prohibition of CASES.sandboxProhibitions) {
    const row = rows.find((r) => prohibition.test(r[0]));
    assert.ok(row, `the sandbox table has no row for ${prohibition}`);
    assert.ok(row.length >= 3 && row.slice(0, 3).every((c) => c.length > 0), `the row for ${prohibition} lacks a reason or an alternative: ${row.join(' | ')}`);
  }
});

When(/^a reader follows the token storage guidance$/, function () {
  const s = ad(this);
  s.blocks = fencedBlocks(s.page).filter((b) => /\b(run|typecheck)\b/.test(b.info));
});

Then(/^the example stores tokens through secure storage and logs only redacted values$/, function () {
  const { blocks, page } = ad(this);
  assert.match(page, /never log/i, 'the guide does not say to never log secrets');
  const code = blocks.map((b) => b.code).join('\n');
  assert.match(code, /host\.secureStorage\.set\(/, 'no example stores a token through host.secureStorage');
  const logs = code.split('\n').filter((l) => /host\.log\./.test(l));
  assert.ok(logs.length > 0, 'no example logs anything, so it cannot show redaction');
  for (const line of logs) {
    if (/token|secret|password|cookie|code/i.test(line)) assert.match(line, /redact/i, `an example logs a secret without redacting it: ${line.trim()}`);
  }
  assert.match(code, /redact/i, 'no example redacts a value before logging it');
});

// ---------------------------------------------------------------- publishing guide

const publishing = (world) => flat(ad(world).page);

When(/^a reader looks up adding a network domain in a new version$/, function () {
  ad(this).found = publishing(this);
});

Then(/^the guide explains that users are asked to consent again before the update applies$/, function () {
  const { found } = ad(this);
  assert.match(found, /\bdomain/i, 'the guide does not discuss adding a network domain');
  assert.match(found, /re-?consent|consent again|asked again|ask(ed)? (them |the user )?again/i, 'the guide does not say users consent again');
  assert.match(found, /before the update (applies|is applied|installs|is installed)/i, 'the guide does not say consent comes before the update applies');
});

When(/^the checklist is read$/, function () {
  const s = ad(this);
  const section = sections(s.page).find((x) => CASES.checklistHeading.test(x.title));
  assert.ok(section, 'the publishing guide has no review checklist section');
  s.items = section.body.split('\n').filter((l) => /^\s*([-*]|\d+\.)\s+/.test(l));
});

Then(/^each item names the command or observable check that proves it$/, function () {
  const { items } = ad(this);
  assert.ok(items.length >= 5, `the checklist has only ${items.length} items`);
  for (const item of items) assert.match(item, /`[^`]+`/, `a checklist item names no command or check: ${item.trim()}`);
});

/** `found` says what `re` asks for, and no sentence of it still keeps one edition from installing plugins. */
function assertBothEditions(found, re, message) {
  assert.match(found, re, message);
  assert.doesNotMatch(found, /\bonly the open edition\b|\bonly in the open edition\b|\bstore (builds?|edition)\b[^.]*\b(only|cannot|do not|does not|don't|never)\b[^.]*\b(install|bundled)/i, 'the guide still says that the store edition cannot install a plugin');
}

When(/^a reader looks up how to distribute a plugin from their own repository$/, function () {
  ad(this).found = publishing(this);
});

Then(/^the guide shows attaching the signed `\.golpo` package to a release, what address listeners paste, how listeners receive later releases as updates, and that both editions of the app install it$/, function () {
  const { found } = ad(this);
  assert.match(found, /attach[^.]*`?\.golpo`?[^.]*release|release[^.]*attach[^.]*`?\.golpo`?/i, 'the guide does not show attaching the .golpo package to a release');
  assert.match(found, /paste[^.]*(github\.com\/[^\s)]+|address|link)|github\.com\/[^\s)]+[^.]*paste/i, 'the guide does not say what address listeners paste');
  assert.match(found, /later releases?[^.]*update|update[^.]*later releases?/i, 'the guide does not say listeners get later releases as updates');
  assertBothEditions(found, /\bboth editions\b[^.]*\binstall/i, 'the guide does not say that both editions install it');
});

When(/^a reader looks up how to distribute a plugin from a repository without building a package archive$/, function () {
  ad(this).found = publishing(this);
});

Then(/^the guide shows committing or attaching `manifest\.json` and the bundle file, with `bundle\.sha256` filled in, to the same directory or release, what link or repository address listeners paste, that a missing signature makes the plugin unverified, and that both editions of the app offer this install path$/, function () {
  // Only the section on two plain files counts: other parts of the guide say the same things about `.golpo` packages.
  const { page } = ad(this);
  const section = sections(page).find((x) => /two plain files/i.test(x.title));
  assert.ok(section, 'the publishing guide has no section on publishing as two plain files');
  const found = flat(section.body);
  const shell = fencedBlocks(section.body).filter((b) => /^sh\b/.test(b.info)).map((b) => b.code).join('\n');
  assert.match(shell, /golpo-plugin pack --unpacked\b[^\n]*--out\b/, 'the section shows no `golpo-plugin pack --unpacked --out` command');
  assert.match(shell, /golpo-plugin verify\b[^\n]*\bunpacked\b/, 'the section shows no `golpo-plugin verify` of the unpacked folder');
  assert.ok(found.includes('`manifest.json`') && found.includes('`bundle.sha256`'), 'the section does not name manifest.json and bundle.sha256');
  assert.match(found, /\b(commit|attach)[^.]*\bsame (web )?(directory|folder|release)\b|\bsame (web )?(directory|folder|release)\b[^.]*\b(commit|attach)/i, 'the section does not say to commit or attach both files to the same directory or release');
  assert.match(found, /listeners paste[^.]*(address|link)[^.]*`manifest\.json`/i, 'the section does not say listeners paste the address of manifest.json');
  assert.match(found, /repository address/i, 'the section does not say how a repository address applies');
  assert.match(found, /(no|missing|without a|not) signature[^.]*unverified|unverified[^.]*(no|missing|without a|not) signature|unsigned[^.]*unverified/i, 'the section does not say a missing signature makes the plugin unverified');
  assertBothEditions(found, /\bboth editions\b[^.]*\b(offer|install)/i, 'the section does not say that both editions offer this install path');
});

// ---------------------------------------------------------------- troubleshooting

When(/^`golpo-plugin validate` reports an error code$/, async function () {
  const s = ad(this);
  sdk(this);
  const project = this.repoDir;
  const manifest = baseManifest();
  delete manifest.name;
  this.writeFile('manifest.json', `${JSON.stringify(manifest, null, 2)}\n`);
  const r = cli(['validate', project]);
  const codes = await validationCodes();
  s.code = codes.find((c) => text(r).includes(c));
  assert.ok(s.code, `golpo-plugin validate reported no known error code (exit ${r.code}):\n${text(r)}`);
});

/** The troubleshooting text for `code`: the section under its heading. */
function entryFor(source, code) {
  // An entry is a heading that contains the code (STYLE.md): a table row or running text is not one.
  const lines = source.split('\n');
  const at = lines.findIndex((l) => /^#{2,6}\s/.test(l) && l.includes(code));
  if (at < 0) return undefined;
  const level = /^#+/.exec(lines[at])[0].length;
  const rest = lines.slice(at + 1);
  const end = rest.findIndex((l) => new RegExp(`^#{1,${level}}\\s`).test(l));
  return (end < 0 ? rest : rest.slice(0, end)).join('\n').trim();
}

Then(/^the troubleshooting page has an entry for that code with a fix$/, function () {
  const s = ad(this);
  const entry = entryFor(s.page, s.code);
  assert.ok(entry, `the troubleshooting page has no entry for ${s.code}`);
  assert.ok(entry.length >= 20, `the entry for ${s.code} is empty: ${entry}`);
  assert.match(entry, /\b(fix|change|add|set|remove|use|run|rename|declare|update)\b/i, `the entry for ${s.code} gives no fix: ${entry}`);
});

When(/^a validation error code has no troubleshooting entry$/, async function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  const [code] = await validationCodes();
  const source = readPage(PAGES.troubleshooting, { docsDir: repo.docs, task: 'REF-719' });
  assert.ok(entryFor(source, code), `the troubleshooting page has no entry for ${code} to remove`);
  const kept = [];
  let skipLevel = 0;
  for (const line of source.split('\n')) {
    const heading = /^(#{1,6})\s/.exec(line);
    if (skipLevel && heading && heading[1].length <= skipLevel) skipLevel = 0;
    if (skipLevel) continue;
    if (heading && line.includes(code)) {
      skipLevel = heading[1].length;
      continue;
    }
    if (/^\s*\|/.test(line) && line.includes(code)) continue;
    kept.push(line);
  }
  writeFileSync(join(repo.docs, PAGES.troubleshooting), kept.join('\n'));
  s.code = code;
  runScript(this, SCRIPTS.troubleshooting, docsArgs(repo.docs), { task: 'REF-715' });
});

Then(/^the coverage check fails naming the code$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the troubleshooting coverage check');
  assert.ok(text(s.last).includes(s.code), `the output does not name ${s.code}:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- code samples

/** Writes a scratch page holding one fenced block and returns where the block starts. */
function sampleScratch(world, name, info, code) {
  const repo = scratchRepo(world);
  const rel = `guides/${name}.md`;
  const file = writePage(repo.docs, rel, `# Sample\n\nSome text.\n\n\`\`\`${info}\n${code}\n\`\`\`\n`);
  const block = fencedBlocks(readFileSync(file, 'utf8'))[0];
  runScript(world, SCRIPTS.samples, [...docsArgs(repo.docs), `guides/${name}`], { task: 'REF-703' });
  return { name, line: block.line };
}

When(/^a sample no longer type-checks against the SDK types$/, function () {
  ad(this).sample = sampleScratch(this, 'broken-sample', 'ts typecheck', "const answer: number = 'not a number';");
});

Then(/^CI fails naming the page and line$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the sample check');
  const { name, line } = s.sample;
  assert.match(text(s.last), new RegExp(`${name}\\.md:(${line}|${line + 1})\\b`), `the output does not name ${name}.md and line ${line} or ${line + 1}:\n${text(s.last)}`);
});

When(/^a fenced code block has no sample mark$/, function () {
  ad(this).sample = sampleScratch(this, 'unmarked-sample', 'ts', 'export const unmarked = 1;');
});

Then(/^the docs check fails naming the page and line$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the docs check');
  const { name, line } = s.sample;
  assert.match(text(s.last), new RegExp(`${name}\\.md:${line}\\b`), `the output does not name ${name}.md and line ${line}:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- coverage

When(/^a host function is added to the types without documentation$/, function () {
  const repo = scratchRepo(this, { copy: ['types'] });
  const file = join(repo.dir, 'packages/plugin_sdk/types/host.d.ts');
  const source = readFileSync(file, 'utf8');
  const patched = source.replace('export interface HostLog {', `export interface HostLog {\n  readonly ${CASES.undocumentedHostMember}: () => void;`);
  assert.notEqual(patched, source, 'host.d.ts has no HostLog interface to extend');
  writeFileSync(file, patched);
  runScript(this, SCRIPTS.coverage, docsArgs(repo.docs), { task: 'REF-720' });
});

Then(/^the coverage check fails naming the function$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the coverage check');
  assert.ok(text(s.last).includes(CASES.undocumentedHostMember), `the output does not name ${CASES.undocumentedHostMember}:\n${text(s.last)}`);
});

When(/^everything is documented$/, function () {
  runScript(this, SCRIPTS.coverage, docsArgs(DOCS_SRC), { task: 'REF-720' });
});

Then(/^the coverage check passes and prints the counts of covered items$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the coverage check');
  for (const kind of [/entry points?/i, /host (functions?|members?)/i, /manifest fields?/i, /error codes?/i]) {
    assert.match(text(s.last), new RegExp(`(${kind.source})[^\\n]*\\d+|\\d+[^\\n]*(${kind.source})`, 'i'), `the output prints no count for ${kind}:\n${text(s.last)}`);
  }
});

// ---------------------------------------------------------------- lockstep, versions, links

When(/^a pull request changes the types and no file under `docs\/plugins\/`$/, function () {
  const s = ad(this);
  s.types = 'packages/plugin_sdk/types/host.d.ts';
  runScript(this, SCRIPTS.lockstep, [...docsArgs(DOCS_SRC), '--changed', s.types], { task: 'REF-721' });
});

Then(/^the lockstep check fails$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the lockstep check');
  assert.match(text(s.last), /docs\/plugins/, `the output does not say docs/plugins/ must change:\n${text(s.last)}`);
  // Control: the same change with a docs change passes.
  const control = runScript(this, SCRIPTS.lockstep, [...docsArgs(DOCS_SRC), '--changed', s.types, '--changed', 'docs/plugins/README.md'], { task: 'REF-721' });
  expectOk(control, 'the lockstep check with a docs change');
});

When(/^a guide states an API version other than the one the SDK targets without marking itself as for an older version$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  const rel = PAGES.tutorial;
  const source = readPage(rel, { docsDir: repo.docs, task: 'REF-704' });
  const changed = source.replace(/^targets:.*$/m, 'targets: "0.9"');
  assert.notEqual(changed, source, 'the getting-started guide has no targets front matter to change (or it already targets 0.9)');
  writeFileSync(join(repo.docs, rel), changed);
  s.guideFile = 'getting-started.md';
  runScript(this, SCRIPTS.lockstep, docsArgs(repo.docs), { task: 'REF-721' });
});

Then(/^the docs check fails naming the guide$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'the version check');
  assert.ok(text(s.last).includes(s.guideFile), `the output does not name ${s.guideFile}:\n${text(s.last)}`);
});

When(/^a page links to a missing page or anchor$/, function () {
  const repo = scratchRepo(this);
  writePage(repo.docs, 'guides/broken-links.md', '# Links\n\nSee [a missing page](missing-page.md) and [a missing anchor](broken-links.md#no-such-anchor).\n');
  runScript(this, SCRIPTS.links, docsArgs(repo.docs), { task: 'REF-721' });
});

Then(/^the link check fails naming the page and the link$/, function () {
  const out = text(ad(this).last);
  expectFailure(ad(this).last, 'the link check');
  assert.ok(out.includes('broken-links.md'), `the output does not name the page:\n${out}`);
  assert.ok(out.includes('missing-page.md'), `the output does not name the missing page link:\n${out}`);
  assert.ok(out.includes('no-such-anchor'), `the output does not name the missing anchor:\n${out}`);
});

// ---------------------------------------------------------------- style and glossary

When(/^a page contains a sentence over the configured length limit$/, function () {
  const repo = scratchRepo(this);
  const sentence = `This sentence keeps going ${'and going '.repeat(CASES.overlongSentenceWords / 2)}until it ends.`;
  writePage(repo.docs, 'guides/long-sentence.md', `# Long\n\n${sentence}\n`);
  runScript(this, SCRIPTS.style, docsArgs(repo.docs), { task: 'REF-722' });
});

Then(/^the style lint reports the page and sentence$/, function () {
  const out = text(ad(this).last);
  expectFailure(ad(this).last, 'the style lint');
  assert.ok(out.includes('long-sentence.md'), `the output does not name the page:\n${out}`);
  assert.ok(out.includes('This sentence keeps going'), `the output does not quote the sentence:\n${out}`);
});

When(/^a guide uses a glossary term$/, function () {
  const s = ad(this);
  s.glossary = readPage(PAGES.glossary, { task: 'REF-719' });
  s.guides = listMarkdown(DOCS_SRC).filter((p) => p.includes('/guides/') && !p.endsWith('/glossary.md'));
  assert.ok(s.guides.length > 0, 'there are no guides');
});

Then(/^its first use links to the glossary entry$/, function () {
  const { glossary, guides } = ad(this);
  const headings = sections(glossary, 3).concat(sections(glossary, 2)).map((x) => x.title.toLowerCase());
  for (const term of CASES.glossaryTerms) {
    assert.equal(headings.filter((h) => h === term.toLowerCase()).length, 1, `the glossary must define "${term}" exactly once`);
  }
  for (const page of guides) {
    // Headings and table rows are not prose: a term there is not its first use (spec: plain-language style and glossary).
    const body = prose(readFileSync(page, 'utf8')).split('\n').filter((l) => !/^#{1,6}\s/.test(l) && !/^\s*\|/.test(l)).join('\n');
    const links = [...body.matchAll(/\[([^\]]*)\]\(([^)\s]+)\)/g)].map((m) => ({ from: m.index, to: m.index + m[0].length, target: m[2] }));
    for (const term of CASES.glossaryTerms) {
      const first = new RegExp(`\\b${term.replace(/ /g, '\\s+')}s?\\b`, 'i').exec(body);
      if (!first) continue;
      const link = links.find((l) => l.from <= first.index && first.index < l.to);
      assert.ok(link && /glossary\.md#/.test(link.target), `${page.slice(DOCS_SRC.length + 1)}: the first use of "${term}" does not link to the glossary`);
    }
  }
  expectOk(runScript(this, SCRIPTS.style, docsArgs(DOCS_SRC), { task: 'REF-722' }), 'the style lint');
});

// ---------------------------------------------------------------- accessibility

When(/^the accessibility checker runs over every built page$/, function () {
  runScript(this, SCRIPTS.a11y, ['--dist', ad(this).dist], { task: 'REF-723' });
});

Then(/^it reports no violations$/, function () {
  const s = ad(this);
  expectOk(s.last, 'the accessibility checker');
  assert.match(text(s.last), /\b(0|no) violations?\b/i, `the checker does not report zero violations:\n${text(s.last)}`);
  const pages = findFiles(s.dist, /\.html$/);
  assert.ok(pages.length > 0, 'the built documentation has no pages');
  for (const page of pages) {
    const html = readFileSync(page, 'utf8');
    const name = page.slice(s.dist.length + 1);
    assert.match(html, /<html[^>]*\blang=/i, `${name}: no lang attribute`);
    assert.match(html, /<meta[^>]*name=["']viewport["']/i, `${name}: no viewport meta (phone width)`);
    assert.match(html, /<a[^>]*href=["']#[^"']+["'][^>]*>[^<]*skip/i, `${name}: no skip link`);
    const levels = [...html.matchAll(/<h([1-6])[\s>]/gi)].map((m) => Number(m[1]));
    assert.equal(levels.filter((l) => l === 1).length, 1, `${name}: expected exactly one h1`);
    levels.forEach((l, i) => assert.ok(i === 0 || l <= levels[i - 1] + 1, `${name}: heading order skips from h${levels[i - 1]} to h${l}`));
    for (const img of html.matchAll(/<img\b[^>]*>/gi)) assert.match(img[0], /\balt=/i, `${name}: image without alt: ${img[0]}`);
  }
  const styles = [...pages, ...findFiles(s.dist, /\.css$/)].map((p) => readFileSync(p, 'utf8')).join('\n');
  assert.match(styles, /prefers-color-scheme/, 'the built documentation has no dark theme');
});

When(/^a page contains an image without alternative text$/, function () {
  const s = ad(this);
  const repo = scratchRepo(this);
  writeFileSync(join(repo.docs, 'guides/pic.png'), Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==', 'base64'));
  writePage(repo.docs, 'guides/no-alt.md', '# Picture\n\n![](pic.png)\n');
  s.page = 'no-alt.md';
  runScript(this, SCRIPTS.build, [...docsArgs(repo.docs), '--out', join(repo.dir, 'site')], { task: 'REF-723' });
});

Then(/^the build fails naming the page$/, function () {
  const s = ad(this);
  expectFailure(s.last, 'docs build');
  assert.ok(text(s.last).includes(s.page), `the output does not name ${s.page}:\n${text(s.last)}`);
});

// ---------------------------------------------------------------- offline documentation in the SDK package

When(/^an author with no network access runs `golpo-plugin docs`$/, function () {
  ad(this).docsCommand = cli(['docs'], { env: { ...process.env, ...OFFLINE_ENV } });
});

Then(/^the local documentation entry page location is printed or opened$/, function () {
  const r = ad(this).docsCommand;
  assert.equal(r.code, 0, `golpo-plugin docs failed:\n${text(r)}`);
  const printed = /(\/\S*index\.html|file:\/\/\S+)/.exec(text(r));
  assert.ok(printed, `golpo-plugin docs printed no entry page location:\n${text(r)}`);
  assert.ok(existsSync(printed[1].replace(/^file:\/\//, '')), `${printed[1]} does not exist`);
});

Then(/^the built docs and the Markdown sources are present$/, function () {
  const files = JSON.parse(this.result.stdout)[0].files.map((f) => f.path);
  for (const wanted of CASES.docsInPackage) assert.ok(files.some((f) => wanted.test(f)), `no file matching ${wanted} among the package files: ${files.join(', ')}`);
});

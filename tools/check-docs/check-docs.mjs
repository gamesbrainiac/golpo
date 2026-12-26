#!/usr/bin/env node
// The short gate for documentation-only changes (owner decision of 2026-12-25): `make check-docs`.
//
// It replaces `make check` for a change that touches nothing but documents, and it REFUSES (exit 2) any
// other change, so it can never stand in for the full gate. Allowed: README.md and Markdown under docs/.
// Not allowed, because other tests or builds read them: openspec/, feature files, documents inside a
// package or plugin, and code samples under docs/plugins/examples/.
//
// It runs every check that reads those documents: relative links of all documents, traceability, the
// podman-only guard, the device checklist checks, marked shell blocks, and, only when the matching
// document changed, the store safe-mode test and the plugin documentation checks.
//
// Usage: node tools/check-docs/check-docs.mjs [--base <ref>] [--plan]
//   --base  what the change is compared with (default main); uncommitted files always count
//   --plan  print what would run and stop
import { execFileSync, spawnSync } from 'node:child_process';
import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

// Working files that agents and the owner leave modified and never commit with their change.
const IGNORED = new Set(['golpo.board.md', 'docs/first-device-test.md']);

export function isDocument(path) {
  return path === 'README.md' || /^docs\/.+\.md$/.test(path);
}

/** Splits changed paths into documents and everything that needs the full gate. */
export function classify(paths) {
  const seen = [...new Set(paths)].filter((p) => p && !IGNORED.has(p)).sort();
  return { documents: seen.filter(isDocument), others: seen.filter((p) => !isDocument(p)) };
}

/** Relative link targets of a Markdown text, without fenced blocks and inline code. */
export function relativeLinks(markdown) {
  const prose = markdown.replace(/^( *)(```|~~~)[\s\S]*?^ *\2.*$/gm, '').replace(/`[^`\n]*`/g, '');
  const targets = [];
  for (const m of prose.matchAll(/\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)/g)) targets.push(m[1]);
  for (const m of prose.matchAll(/^\s*\[[^\]]+\]:\s*<?([^\s>]+)>?/gm)) targets.push(m[1]);
  return targets.filter((t) => !/^([a-z][a-z0-9+.-]*:|\/\/|#)/i.test(t));
}

/** Links in `documents` whose file does not exist, as "document: target". */
export function brokenLinks(root, documents) {
  const broken = [];
  for (const doc of documents) {
    for (const target of relativeLinks(readFileSync(join(root, doc), 'utf8'))) {
      const path = decodeURIComponent(target.split(/[#?]/)[0]);
      const file = path.startsWith('/') ? join(root, path) : resolve(root, dirname(doc), path);
      if (!existsSync(file)) broken.push(`${doc}: ${target}`);
    }
  }
  return broken;
}

/**
 * The commands to run for the changed documents, besides the link check: name, command, folder, extra
 * environment. Only the plugin docs check gets GOLPO_DOCS_BASE: the scenarios run that same check in
 * throwaway folders without git, where the variable makes it fail.
 */
export function plan(documents, base = 'main') {
  const steps = [
    ['trace', ['node', 'tools/trace/trace.mjs']],
    ['podman-only guard', ['sh', 'tools/guardrails/no-docker.sh']],
    ['device checklists', ['node', '--test',
      'tools/guardrails/test/playback-device-checklist.test.mjs',
      'tools/guardrails/test/downloads-device-checklist.test.mjs']],
    ['marked shell blocks', ['node', 'tools/docs-check/docs-check.mjs']],
  ];
  if (documents.includes('docs/store-safe-mode.md')) {
    steps.push(['store safe-mode test', ['fvm', 'dart', 'test', 'test/install/safe_mode_test.dart'], 'packages/golpo_plugin_host']);
  }
  if (documents.some((d) => d.startsWith('docs/plugins/'))) {
    steps.push(['plugin docs checks', ['npm', 'run', 'check:docs'], 'packages/plugin_sdk', { GOLPO_DOCS_BASE: base }]);
    steps.push(['SDK tests', ['npm', 'test'], 'packages/plugin_sdk']);
    steps.push(['plugin docs scenarios', ['npm', 'test', '--', '--tags', '@plugin-author-docs and not @wip'], 'tools']);
  }
  return steps;
}

function git(root, ...args) {
  return execFileSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: 64 << 20 });
}

export function changedPaths(root, base) {
  const from = git(root, 'merge-base', base, 'HEAD').trim();
  // --no-renames: a rename lists both names, so moving code out of the way is seen.
  const tracked = git(root, 'diff', '--name-only', '--no-renames', '-z', from).split('\0');
  const untracked = git(root, 'ls-files', '--others', '--exclude-standard', '-z').split('\0');
  return [...tracked, ...untracked].filter(Boolean);
}

function main(argv) {
  const root = git(process.cwd(), 'rev-parse', '--show-toplevel').trim();
  const at = argv.indexOf('--base');
  const base = at >= 0 ? argv[at + 1] : 'main';
  const { documents, others } = classify(changedPaths(root, base));
  if (others.length > 0) {
    console.error(`check-docs: this change is not documentation only; run \`make check\`. Other files:\n  ${others.join('\n  ')}`);
    return 2;
  }
  if (documents.length === 0) {
    console.error(`check-docs: no document changed against ${base}; nothing was checked.`);
    return 2;
  }
  console.log(`check-docs: ${documents.length} document(s) changed:\n  ${documents.join('\n  ')}`);
  const steps = plan(documents, base);
  if (argv.includes('--plan')) {
    for (const [name] of [['links'], ...steps]) console.log(`would run: ${name}`);
    return 0;
  }
  const results = [];
  // All documents, not only the changed ones: a deleted or moved page breaks links elsewhere.
  const all = git(root, 'ls-files', '--cached', '--others', '--exclude-standard', '-z').split('\0')
    .filter((p) => isDocument(p) && existsSync(join(root, p)) && statSync(join(root, p)).isFile());
  const broken = brokenLinks(root, [...new Set(all)]);
  for (const b of broken) console.error(`broken link in ${b}`);
  results.push([broken.length === 0, 'links']);
  for (const [name, [command, ...args], cwd, extra] of steps) {
    console.log(`\n== ${name}`);
    const r = spawnSync(command, args, {
      cwd: join(root, cwd ?? '.'), stdio: 'inherit', env: { ...process.env, ...extra },
    });
    if (r.error) console.error(`check-docs: could not run ${command}: ${r.error.message}`);
    results.push([r.status === 0, name]);
  }
  console.log('');
  for (const [ok, name] of results) console.log(`${ok ? 'PASS' : 'FAIL'} ${name}`);
  return results.every(([ok]) => ok) ? 0 : 1;
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exitCode = main(process.argv.slice(2));
}

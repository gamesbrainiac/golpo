#!/usr/bin/env node
// Traceability check: every scenario of an enforced capability's spec needs a
// feature scenario with the same normalised name under features/<capability>/.
//
// Usage: node tools/trace/trace.mjs [--root <dir>] [--json]
//   --root <dir>  repository root (default: nearest ancestor with golpo.board.md, else cwd)
//   --json        print the report as JSON instead of text
//
// Exit codes:
//   0  every enforced capability is covered (warnings and deferred do not matter)
//   1  missing feature scenarios, duplicate scenario names, a feature tag error
//      (@wip without a task id, or a scenario with no layer tag), or @wip in an archived capability
//   2  usage or configuration error (bad option, malformed in-progress.txt,
//      listed spec file missing)
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { parseSpec, findSpecFiles } from './parse-spec.mjs';
import { parseFeature, findFeatureFiles } from './parse-feature.mjs';
import { parseInProgress } from './in-progress.mjs';
import { compare } from './compare.mjs';

class UsageError extends Error {}

function findRoot(from) {
  for (let d = resolve(from); ; d = dirname(d)) {
    if (existsSync(join(d, 'golpo.board.md'))) return d;
    if (dirname(d) === d) return resolve(from);
  }
}

function parseArgs(argv) {
  const opts = { root: null, json: false };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--json') opts.json = true;
    else if (argv[i] === '--root') {
      if (!argv[i + 1]) throw new UsageError('--root needs a directory');
      opts.root = resolve(argv[++i]);
    } else throw new UsageError(`unknown argument "${argv[i]}"`);
  }
  opts.root ??= findRoot(process.cwd());
  return opts;
}

function load(root) {
  const rel = (p) => relative(root, p);
  const specs = findSpecFiles(root).map((f) => ({
    capability: f.capability, change: f.change, path: rel(f.path),
    scenarios: parseSpec(readFileSync(f.path, 'utf8'), rel(f.path)),
  }));
  const features = findFeatureFiles(root).map((p) => parseFeature(readFileSync(p, 'utf8'), rel(p)));
  const ipPath = join(root, 'tools/trace/in-progress.txt');
  const inProgress = existsSync(ipPath)
    ? parseInProgress(readFileSync(ipPath, 'utf8'), 'tools/trace/in-progress.txt')
    : [];
  for (const e of inProgress) {
    const p = `openspec/changes/${e.change}/specs/${e.capability}/spec.md`;
    if (!existsSync(join(root, p))) {
      throw new UsageError(`tools/trace/in-progress.txt:${e.line}: spec file ${p} does not exist`);
    }
  }
  return { specs, features, inProgress };
}

function pad(rows) {
  const w = rows[0].map((_, c) => Math.max(...rows.map((r) => String(r[c]).length)));
  return rows.map((r) => r.map((v, c) => (c === 0 ? String(v).padEnd(w[c]) : String(v).padStart(w[c]))).join('  '));
}

function render(r) {
  const out = [];
  if (r.capabilities.length) {
    out.push(...pad([['capability', 'spec', 'covered', 'deferred', 'missing', 'orphans'],
      ...r.capabilities.map((c) => [c.capability, c.specScenarios, c.covered, c.deferred, c.missing, c.orphans])]));
  } else out.push('No enforced capabilities.');
  if (r.missing.length) {
    out.push('', 'Missing feature scenarios:');
    for (const m of r.missing) {
      out.push(`  ${m.capability}: ${m.name}`, `    requirement: ${m.requirement}`,
        `    spec: ${m.path}:${m.line}`, `    expected under: ${m.expectedDir}`);
    }
  }
  if (r.duplicates.length) {
    out.push('', 'Duplicate scenario names (error):');
    for (const d of r.duplicates) out.push(`  ${d.capability}: ${d.name} (${d.kind}) ${d.path}:${d.line}`);
  }
  if (r.tagErrors.length) {
    out.push('', 'Feature tag errors (error; @wip needs a task id, every scenario needs a layer tag):');
    for (const e of r.tagErrors) out.push(`  ${e.path}:${e.line}: ${e.name} (${e.message})`);
  }
  if (r.archivedWip.length) {
    out.push('', '@wip in an archived capability (error, remove the tag or finish the work):');
    for (const e of r.archivedWip) out.push(`  ${e.capability}: ${e.name} [${e.taskId}] ${e.path}:${e.line}`);
  }
  if (r.deferred.length) {
    out.push('', `Deferred (@wip), ${r.deferred.length}:`);
    for (const d of r.deferred) out.push(`  ${d.capability}: ${d.name} [${d.taskId ?? 'no task id'}] ${d.path}:${d.line}`);
  }
  if (r.ownerRun.length) {
    out.push('', `Owner-run (@owner-run), ${r.ownerRun.length}:`);
    for (const d of r.ownerRun) out.push(`  ${d.capability}: ${d.name} ${d.path}:${d.line}`);
  }
  if (r.hostOnly.length) {
    out.push('', `Host-only (@host), ${r.hostOnly.length}:`);
    for (const d of r.hostOnly) out.push(`  ${d.capability}: ${d.name} ${d.path}:${d.line}`);
  }
  if (r.orphans.length || r.unknownFeatureDirs.length) {
    out.push('', 'Warnings:');
    for (const o of r.orphans) out.push(`  orphan feature scenario ${o.capability}: ${o.name} (${o.path}:${o.line})`);
    for (const u of r.unknownFeatureDirs) out.push(`  feature directory matches no capability: ${u.dir} (${u.path})`);
  }
  if (r.notEnforced.length) {
    out.push('', 'Not yet enforced:');
    for (const n of r.notEnforced) out.push(`  ${n.capability} (${n.change}): ${n.scenarios} scenarios`);
  }
  const t = r.totals;
  out.push('', `${r.ok ? 'OK' : 'FAIL'}: ${t.enforcedCapabilities} enforced, ${t.notEnforcedCapabilities} not yet enforced; ` +
    `${t.covered}/${t.specScenarios} covered, ${t.deferred} deferred, ${t.ownerRun} owner-run, ${t.hostOnly} host-only, ${t.missing} missing, ` +
    `${t.orphans} orphans, ${t.duplicates} duplicates, ${t.tagErrors + t.archivedWip} tag errors`);
  return out.join('\n');
}

try {
  const opts = parseArgs(process.argv.slice(2));
  const report = compare(load(opts.root));
  console.log(opts.json ? JSON.stringify(report, null, 2) : render(report));
  process.exit(report.ok ? 0 : 1);
} catch (e) {
  if (!(e instanceof UsageError) && !/in-progress/.test(e.message)) throw e;
  console.error(`trace: ${e.message}`);
  process.exit(2);
}

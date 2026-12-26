import { normaliseName } from './normalise.mjs';
import { isRemoved } from './parse-spec.mjs';
import { classify, featureTagErrors } from '../bdd/tags.mjs';

/**
 * Pure traceability comparison.
 *
 * input:
 *   specs:    [{capability, change|null, path, scenarios}]  parsed spec files (archived and active)
 *   features: [{path, capability, scenarios}]               parsed feature files
 *   inProgress: [{change, capability}]                      entries of in-progress.txt
 *
 * A capability is enforced when it has an archived spec or an in-progress entry.
 * Returns a report object; see `ok` and the arrays `missing`, `duplicates`,
 * `orphans`, `deferred`, `notEnforced`, `unknownFeatureDirs`.
 */
export function compare({ specs, features, inProgress = [] }) {
  const listed = new Set(inProgress.map((e) => `${e.change}:${e.capability}`));
  const isEnforcedSpec = (s) => s.change === null || listed.has(`${s.change}:${s.capability}`);
  const knownCaps = new Set(specs.map((s) => s.capability));
  const enforcedCaps = [...new Set(specs.filter(isEnforcedSpec).map((s) => s.capability))].sort();

  const report = {
    capabilities: [], missing: [], duplicates: [], orphans: [], deferred: [],
    notEnforced: [], unknownFeatureDirs: [], tagErrors: [], archivedWip: [], ownerRun: [], hostOnly: [], ok: true,
  };

  // Tag rules (tools/bdd/tags.mjs) apply to every feature scenario, enforced or not.
  const archivedCaps = new Set(specs.filter((s) => s.change === null).map((s) => s.capability));
  for (const f of features) {
    for (const sc of f.scenarios) {
      const c = classify(sc.tags);
      const at = { capability: f.capability, name: sc.name, path: f.path, line: sc.line };
      for (const message of featureTagErrors(sc.tags)) report.tagErrors.push({ ...at, message });
      if (c.kind === 'deferred' && !c.error && archivedCaps.has(f.capability)) report.archivedWip.push({ ...at, taskId: c.taskId });
      else if (c.kind === 'owner-run') report.ownerRun.push(at);
      if (sc.tags.some((t) => t.name === 'host')) report.hostOnly.push(at);
    }
  }

  for (const capability of enforcedCaps) {
    const dir = `features/${capability}/`;
    const specMap = new Map(); // normalised name -> first spec scenario
    for (const spec of specs.filter((s) => s.capability === capability && isEnforcedSpec(s))) {
      const seen = new Set();
      for (const sc of spec.scenarios.filter((x) => !isRemoved(x))) {
        const key = normaliseName(sc.name);
        if (seen.has(key)) {
          report.duplicates.push({ kind: 'spec', capability, name: sc.name, path: spec.path, line: sc.line });
        }
        seen.add(key);
        if (!specMap.has(key)) specMap.set(key, { ...sc, path: spec.path });
      }
    }

    const featMap = new Map(); // normalised name -> feature scenario
    for (const f of features.filter((x) => x.capability === capability)) {
      for (const sc of f.scenarios) {
        const key = normaliseName(sc.name);
        if (featMap.has(key)) {
          report.duplicates.push({ kind: 'feature', capability, name: sc.name, path: f.path, line: sc.line });
        } else featMap.set(key, { ...sc, path: f.path });
      }
    }

    const row = { capability, specScenarios: specMap.size, covered: 0, deferred: 0, missing: 0, orphans: 0 };
    for (const [key, sp] of specMap) {
      const fs = featMap.get(key);
      if (!fs) {
        row.missing++;
        report.missing.push({
          capability, requirement: sp.requirement, name: sp.name, path: sp.path, line: sp.line, expectedDir: dir,
        });
        continue;
      }
      row.covered++;
      const wip = wipOf(fs);
      if (wip) {
        row.deferred++;
        report.deferred.push({ capability, name: fs.name, taskId: wip.taskId, path: fs.path, line: fs.line });
      }
    }
    for (const [key, fs] of featMap) {
      if (specMap.has(key) || fs.tags.some((t) => t.name === 'extra')) continue;
      row.orphans++;
      report.orphans.push({ capability, name: fs.name, path: fs.path, line: fs.line });
    }
    report.capabilities.push(row);
  }

  const enforcedSet = new Set(enforcedCaps);
  const notEnforcedMap = new Map();
  for (const s of specs) {
    if (enforcedSet.has(s.capability)) continue;
    const e = notEnforcedMap.get(s.capability) ?? { capability: s.capability, change: s.change, scenarios: 0 };
    e.scenarios += s.scenarios.filter((x) => !isRemoved(x)).length;
    notEnforcedMap.set(s.capability, e);
  }
  report.notEnforced = [...notEnforcedMap.values()].sort((a, b) => a.capability.localeCompare(b.capability));

  const warnedDirs = new Set();
  for (const f of features) {
    if (f.capability && knownCaps.has(f.capability)) continue;
    const dir = f.capability ?? '(features root)';
    if (warnedDirs.has(dir)) continue;
    warnedDirs.add(dir);
    report.unknownFeatureDirs.push({ dir, path: f.path });
  }

  const sum = (k) => report.capabilities.reduce((n, r) => n + r[k], 0);
  report.totals = {
    enforcedCapabilities: report.capabilities.length,
    notEnforcedCapabilities: report.notEnforced.length,
    specScenarios: sum('specScenarios'), covered: sum('covered'), deferred: sum('deferred'),
    missing: sum('missing'), orphans: sum('orphans'), duplicates: report.duplicates.length,
    ownerRun: report.ownerRun.length, hostOnly: report.hostOnly.length,
    tagErrors: report.tagErrors.length, archivedWip: report.archivedWip.length,
  };
  report.ok = report.totals.missing === 0 && report.totals.duplicates === 0 &&
    report.totals.tagErrors === 0 && report.totals.archivedWip === 0;
  return report;
}

/**
 * Whether a feature scenario is deferred work: {taskId} (null when the `@wip`
 * has no valid id, which compare() reports as an error) or null.
 */
export function wipOf(scenario) {
  const c = classify(scenario.tags);
  return c.kind === 'deferred' ? { taskId: c.taskId } : null;
}

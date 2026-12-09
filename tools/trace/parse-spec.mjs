import { readdirSync, readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';

const FENCE = /^\s*(```|~~~)/;

/**
 * Parse scenarios out of an OpenSpec spec file.
 * Returns [{name, line, requirement, section}] (line is 1-based). `section` is
 * the `## ...` heading text such as "ADDED Requirements" (null if none, e.g.
 * archived specs under a "## Requirements" heading return that heading).
 */
export function parseSpec(text, path = '') {
  const scenarios = [];
  let inFence = null;
  let requirement = null;
  let section = null;
  const lines = text.split(/\r?\n/);
  lines.forEach((raw, i) => {
    const fence = raw.match(FENCE);
    if (fence) {
      if (!inFence) inFence = fence[1];
      else if (fence[1] === inFence) inFence = null;
      return;
    }
    if (inFence) return;
    let m;
    if ((m = raw.match(/^##\s+(?!#)(.*?)\s*$/))) {
      section = m[1];
      requirement = null;
    } else if ((m = raw.match(/^###\s+Requirement:\s*(.*?)\s*$/))) {
      requirement = m[1];
    } else if ((m = raw.match(/^####\s+Scenario:\s*(.*?)\s*$/))) {
      scenarios.push({ name: m[1], line: i + 1, requirement, section, path });
    }
  });
  return scenarios;
}

/** Convenience: is this scenario one a delta spec removes? */
export function isRemoved(scenario) {
  return /^REMOVED\b/i.test(scenario.section ?? '');
}

function dirs(p) {
  return existsSync(p) ? readdirSync(p, { withFileTypes: true }).filter((d) => d.isDirectory()).map((d) => d.name).sort() : [];
}

/**
 * Locate spec files under a repo root. Returns [{path, change, capability}]:
 * archived `openspec/specs/<cap>/spec.md` has change null; active
 * `openspec/changes/<change>/specs/<cap>/spec.md` (not `archive/`) has the change.
 * `path` is absolute (joined onto root).
 */
export function findSpecFiles(root) {
  const out = [];
  for (const capability of dirs(join(root, 'openspec/specs'))) {
    const path = join(root, 'openspec/specs', capability, 'spec.md');
    if (existsSync(path)) out.push({ path, change: null, capability });
  }
  for (const change of dirs(join(root, 'openspec/changes'))) {
    if (change === 'archive') continue;
    for (const capability of dirs(join(root, 'openspec/changes', change, 'specs'))) {
      const path = join(root, 'openspec/changes', change, 'specs', capability, 'spec.md');
      if (existsSync(path)) out.push({ path, change, capability });
    }
  }
  return out;
}

/** Read and parse a located spec file. */
export function readSpecFile(file) {
  return parseSpec(readFileSync(file.path, 'utf8'), file.path);
}

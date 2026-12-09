import { readdirSync, readFileSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import { TASK_ID } from '../bdd/tags.mjs';

const KEYWORDS = /^\s*(Scenario Outline|Scenario Template|Scenario|Example):\s*(.*?)\s*$/;

/** Parse one tag line into [{name, value}]; "@wip FND-207" and "@wip @FND-207" give wip with value FND-207. */
function parseTagLine(line) {
  const tokens = line.trim().split(/\s+/);
  const tags = [];
  for (const t of tokens) {
    if (t.startsWith('#')) break; // trailing comment
    if (t.startsWith('@')) {
      const last = tags[tags.length - 1];
      // "@wip @FND-207": the task id tag directly after @wip is its argument.
      if (last && last.name === 'wip' && last.value === null && TASK_ID.test(t.slice(1))) last.value = t.slice(1);
      else tags.push({ name: t.slice(1), value: null });
    } else if (tags.length) tags[tags.length - 1].value ??= t; // argument follows the tag
  }
  return tags;
}

/**
 * Parse a feature file. Returns {path, capability, name, tags, scenarios}.
 * scenarios: [{name, line, kind: 'scenario'|'outline', tags}] where tags are
 * feature tags plus scenario tags, each {name, value}. Outlines count once.
 * `capability` is the directory under `features/` in `path` (or null).
 */
export function parseFeature(text, path = '') {
  const feature = { path, capability: capabilityOf(path), name: null, tags: [], scenarios: [] };
  let pending = [];
  let fence = null; // closing delimiter of an open doc string
  let seenFeature = false;
  text.split(/\r?\n/).forEach((raw, i) => {
    const t = raw.trim();
    if (fence) {
      if (t.startsWith(fence)) fence = null;
      return;
    }
    if (t.startsWith('"""') || t.startsWith('```')) {
      fence = t.slice(0, 3);
      return;
    }
    if (t === '' || t.startsWith('#')) return;
    if (t.startsWith('@')) {
      pending.push(...parseTagLine(t));
      return;
    }
    let m;
    if (!seenFeature && (m = t.match(/^Feature:\s*(.*)$/))) {
      seenFeature = true;
      feature.name = m[1];
      feature.tags = pending;
      pending = [];
    } else if ((m = raw.match(KEYWORDS))) {
      const outline = /Outline|Template/.test(m[1]);
      feature.scenarios.push({
        name: m[2],
        line: i + 1,
        kind: outline ? 'outline' : 'scenario',
        tags: [...feature.tags, ...pending],
      });
      pending = [];
    } else {
      pending = []; // tags never carry past other keywords (Examples:, Background:, steps)
    }
  });
  return feature;
}

function capabilityOf(path) {
  const parts = path.split(/[\\/]/);
  const i = parts.lastIndexOf('features');
  return i >= 0 && parts.length - i >= 3 ? parts[i + 1] : null;
}

/** All .feature files under `<root>/features`, sorted. */
export function findFeatureFiles(root) {
  const base = join(root, 'features');
  const out = [];
  const walk = (dir) => {
    if (!existsSync(dir)) return;
    for (const e of readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const p = join(dir, e.name);
      if (e.isDirectory()) walk(p);
      else if (e.name.endsWith('.feature')) out.push(p);
    }
  };
  walk(base);
  return out;
}

export function readFeatureFile(path) {
  return parseFeature(readFileSync(path, 'utf8'), path);
}

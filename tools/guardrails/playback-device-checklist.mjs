// Keeps docs/playback-device-checklist.md in step with the playback specs (add-playback task 2.9).
//
// The document lists every playback scenario that needs a real device as a numbered check:
//   #### Check 12. Scenario: Phone call interrupts
//   - Capability: playback-background
//   - Status / Device / Set up / Steps / Expect / Result: ...
// `checklistProblems` returns the reasons the document is stale or malformed (empty = fine):
//   - a scenario tagged @owner-run in a playback feature file has no check with its capability and name;
//   - a check names a capability and scenario that no playback spec has (renamed or removed);
//   - two checks share a number or a (capability, name); numbers are not 1, 2, 3, ...;
//   - a check lacks one of the fields REQUIRED_FIELDS.
// Pure over the repository root and the document text; reads specs and feature files only.
import { readFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findFeatureFiles, readFeatureFile } from '../trace/parse-feature.mjs';
import { findSpecFiles, isRemoved, readSpecFile } from '../trace/parse-spec.mjs';

export const repoRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..');
export const DOC_PATH = 'docs/playback-device-checklist.md';

/** The capabilities of the add-playback change. */
export const PLAYBACK_CAPABILITIES = [
  'audio-output',
  'bookmarks',
  'playback-background',
  'playback-engine',
  'player-ui',
  'sleep-timer',
];

export const REQUIRED_FIELDS = ['Capability', 'Status', 'Device', 'Set up', 'Steps', 'Expect', 'Result'];

const HEADING = /^####\s+Check\s+(\d+)\.\s+Scenario:\s*(.*?)\s*$/;
const FIELD = /^-\s+(Capability|Status|Device|Set up|Steps|Expect|Result):\s*(.*?)\s*$/;

/** Parses the checks of the document: [{number, name, line, fields: {Name: value}}]. */
export function parseChecks(text) {
  const checks = [];
  let current = null;
  text.split(/\r?\n/).forEach((raw, i) => {
    let m;
    if ((m = raw.match(HEADING))) {
      current = { number: Number(m[1]), name: m[2], line: i + 1, fields: {} };
      checks.push(current);
    } else if (/^#{1,4}\s/.test(raw)) {
      current = null; // any other heading ends the check
    } else if (current && (m = raw.match(FIELD)) && !(m[1] in current.fields)) {
      current.fields[m[1]] = m[2];
    }
  });
  return checks;
}

const key = (capability, name) => `${capability}\u0000${name}`;

/** Playback spec scenarios (active change and archived), as a Map key -> {capability, name}. */
export function playbackSpecScenarios(root) {
  const out = new Map();
  for (const file of findSpecFiles(root)) {
    if (!PLAYBACK_CAPABILITIES.includes(file.capability)) continue;
    for (const sc of readSpecFile(file)) {
      if (!isRemoved(sc)) out.set(key(file.capability, sc.name), { capability: file.capability, name: sc.name });
    }
  }
  return out;
}

/** Playback feature scenarios tagged @owner-run: [{capability, name, path, line}]. */
export function ownerRunScenarios(root) {
  const out = [];
  for (const path of findFeatureFiles(root)) {
    const feature = readFeatureFile(path);
    if (!PLAYBACK_CAPABILITIES.includes(feature.capability)) continue;
    for (const sc of feature.scenarios) {
      if (sc.tags.some((t) => t.name === 'owner-run')) {
        out.push({ capability: feature.capability, name: sc.name, path, line: sc.line });
      }
    }
  }
  return out;
}

/** The reasons the document at `root` (or `text`, when given) is stale or malformed. */
export function checklistProblems(root = repoRoot, text = readFileSync(join(root, DOC_PATH), 'utf8')) {
  const problems = [];
  const checks = parseChecks(text);
  if (checks.length === 0) problems.push(`${DOC_PATH}: no "#### Check N. Scenario: <name>" headings found`);

  const specs = playbackSpecScenarios(root);
  const seenNumbers = new Set();
  const listed = new Set();
  checks.forEach((check, index) => {
    const where = `${DOC_PATH}:${check.line} Check ${check.number} "${check.name}"`;
    if (seenNumbers.has(check.number)) problems.push(`${where}: number used twice`);
    seenNumbers.add(check.number);
    if (check.number !== index + 1) problems.push(`${where}: expected number ${index + 1}`);
    for (const field of REQUIRED_FIELDS) {
      if (!check.fields[field]) problems.push(`${where}: missing "- ${field}:" line`);
    }
    const capability = check.fields.Capability ?? '';
    const k = key(capability, check.name);
    if (listed.has(k)) problems.push(`${where}: listed twice for ${capability}`);
    listed.add(k);
    if (!specs.has(k)) problems.push(`${where}: no scenario "${check.name}" in the ${capability || '(no capability)'} spec`);
  });

  for (const sc of ownerRunScenarios(root)) {
    if (!listed.has(key(sc.capability, sc.name))) {
      problems.push(
        `${sc.path.replace(`${root}/`, '')}:${sc.line} @owner-run scenario "${sc.name}" (${sc.capability}) has no check in ${DOC_PATH}`,
      );
    }
  }
  return problems;
}

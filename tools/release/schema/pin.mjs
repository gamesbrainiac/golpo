// Schema-pin change detector (add-open-distribution task 3.3, spec scenario "Schema pin change").
// altstore-source.schema.pin.json records the SHA-256 of altstore-source.schema.json. The check fails when
// the schema's hash differs from the recorded one, i.e. the schema changed without the owner updating the
// marker. Updating the marker (`node pin.mjs --print`) is the owner-review step; a pull request that touches
// the marker is the review request. `approvedBy` must be filled in by the owner.
//
// CLI: node pin.mjs            exit 0 `schema pin ok` (a note when approvedBy is still "pending-owner")
//                              exit 1 `schema-pin: ...` on stderr when the schema changed without the marker
//      node pin.mjs --schema <file> --pin <file>   check other copies (used by the scenario tests)
//      node pin.mjs --print    prints the hash of the current schema
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = dirname(fileURLToPath(import.meta.url));
export const SCHEMA_PATH = join(dir, 'altstore-source.schema.json');
export const PIN_PATH = join(dir, 'altstore-source.schema.pin.json');
export const PENDING = 'pending-owner';

export const hashFile = (file) => createHash('sha256').update(readFileSync(file)).digest('hex');

/** { ok, pending, problems[] } for a schema file and its marker file. */
export function checkPin(schemaPath = SCHEMA_PATH, pinPath = PIN_PATH) {
  const problems = [];
  let pin;
  try {
    pin = JSON.parse(readFileSync(pinPath, 'utf8'));
  } catch (e) {
    return { ok: false, pending: false, problems: [`marker ${pinPath} unreadable: ${e.message}`] };
  }
  if (typeof pin.approvedBy !== 'string' || pin.approvedBy.trim() === '') problems.push('marker has no approvedBy');
  const actual = hashFile(schemaPath);
  if (pin.schemaSha256 !== actual) {
    problems.push(`the schema changed (sha256 ${actual}) without an owner-approved marker (recorded ${pin.schemaSha256}); the owner reviews the change and updates altstore-source.schema.pin.json`);
  }
  return { ok: problems.length === 0, pending: pin.approvedBy === PENDING, problems };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const option = (name, fallback) => (args.includes(name) ? args[args.indexOf(name) + 1] : fallback);
  if (args.includes('--print')) {
    process.stdout.write(`${hashFile(SCHEMA_PATH)}\n`);
  } else {
    const r = checkPin(option('--schema', SCHEMA_PATH), option('--pin', PIN_PATH));
    for (const p of r.problems) process.stderr.write(`schema-pin: ${p}\n`);
    if (r.ok) process.stdout.write(`schema pin ok${r.pending ? ' (owner review still pending: approvedBy is "pending-owner")' : ''}\n`);
    process.exit(r.ok ? 0 : 1);
  }
}

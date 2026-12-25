// Validates an AltStore source against the pinned schema (add-open-distribution task 3.3, spec "Source is
// validated against a pinned schema"). Plain Node, no dependency: a small validator for exactly the JSON
// Schema keywords altstore-source.schema.json uses; any other keyword in a schema throws, so the schema
// cannot silently use something that is not enforced. validateSource adds the checks a schema cannot
// express (version rules of ../version.mjs, URL agrees with version, newest first, no release candidate).
//
// CLI: node validate.mjs <source.json> [--schema <file>]
//   Exit 0 and `source valid`; exit 1 with one `<path>: <reason>` line per problem on stderr; exit 2 on bad usage.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { computeVersion, VersionError } from '../version.mjs';

export const SCHEMA_FILE = join(dirname(fileURLToPath(import.meta.url)), 'altstore-source.schema.json');

const ANNOTATIONS = new Set(['$schema', '$id', '$comment', 'title', 'description', '$defs']);
const KEYWORDS = new Set(['type', 'required', 'properties', 'additionalProperties', 'items', 'minItems', 'maxItems',
  'enum', 'const', 'pattern', 'minimum', 'maximum', 'minLength', '$ref']);

const kind = (v) => (v === null ? 'null' : Array.isArray(v) ? 'array' : Number.isInteger(v) ? 'integer' : typeof v);
const typeOk = (want, v) => (want === 'number' ? typeof v === 'number' : want === 'integer' ? Number.isInteger(v) : kind(v) === want);
const show = (v) => (typeof v === 'string' ? JSON.stringify(v) : JSON.stringify(v) ?? String(v));
const child = (path, key) => (typeof key === 'number' ? `${path}[${key}]` : `${path}.${key}`);

/** Errors of `value` against `schema` (root schema supplies $defs): array of { path, message }. */
export function validateSchema(value, schema, root = schema, path = '$', errors = []) {
  for (const key of Object.keys(schema)) {
    if (!KEYWORDS.has(key) && !ANNOTATIONS.has(key)) throw new Error(`schema keyword "${key}" is not supported by the validator`);
  }
  const add = (message) => errors.push({ path, message });
  if (schema.$ref !== undefined) {
    const m = /^#\/\$defs\/([A-Za-z0-9_]+)$/.exec(schema.$ref);
    const target = m && root.$defs?.[m[1]];
    if (!target) throw new Error(`unresolved $ref ${schema.$ref}`);
    return validateSchema(value, target, root, path, errors);
  }
  if (schema.type !== undefined && !typeOk(schema.type, value)) {
    add(`must be of type ${schema.type}, got ${kind(value)}`);
    return errors;
  }
  if (schema.const !== undefined && value !== schema.const) add(`must equal ${show(schema.const)}, got ${show(value)}`);
  if (schema.enum !== undefined && !schema.enum.includes(value)) add(`must be one of ${show(schema.enum)}, got ${show(value)}`);
  if (typeof value === 'string') {
    if (schema.minLength !== undefined && value.length < schema.minLength) add(`must have at least ${schema.minLength} characters`);
    if (schema.pattern !== undefined && !new RegExp(schema.pattern).test(value)) add(`${show(value)} does not match ${schema.pattern}`);
  }
  if (typeof value === 'number') {
    if (schema.minimum !== undefined && value < schema.minimum) add(`must be at least ${schema.minimum}, got ${value}`);
    if (schema.maximum !== undefined && value > schema.maximum) add(`must be at most ${schema.maximum}, got ${value}`);
  }
  if (Array.isArray(value)) {
    if (schema.minItems !== undefined && value.length < schema.minItems) add(`must have at least ${schema.minItems} items`);
    if (schema.maxItems !== undefined && value.length > schema.maxItems) add(`must have at most ${schema.maxItems} items`);
    if (schema.items !== undefined) value.forEach((item, i) => validateSchema(item, schema.items, root, child(path, i), errors));
  }
  if (kind(value) === 'object') {
    for (const key of schema.required ?? []) {
      if (!Object.hasOwn(value, key)) errors.push({ path: child(path, key), message: 'is required but missing' });
    }
    const props = schema.properties ?? {};
    for (const [key, v] of Object.entries(value)) {
      if (Object.hasOwn(props, key)) validateSchema(v, props[key], root, child(path, key), errors);
      else if (schema.additionalProperties === false) errors.push({ path: child(path, key), message: 'is not an allowed property' });
      else if (typeof schema.additionalProperties === 'object') validateSchema(v, schema.additionalProperties, root, child(path, key), errors);
    }
  }
  return errors;
}

/** Schema errors plus the code-level rules; returns [] for a valid source. */
export function validateSource(source, schema = JSON.parse(readFileSync(SCHEMA_FILE, 'utf8'))) {
  const errors = validateSchema(source, schema);
  if (errors.length > 0 || !Array.isArray(source.apps)) return errors;
  source.apps.forEach((app, a) => {
    let previous = null;
    (app.versions ?? []).forEach((entry, v) => {
      const path = `$.apps[${a}].versions[${v}]`;
      let parsed;
      try {
        parsed = computeVersion(`v${entry.version}`);
      } catch (e) {
        if (!(e instanceof VersionError)) throw e;
        errors.push({ path: `${path}.version`, message: e.message });
        return;
      }
      if (parsed.prerelease) errors.push({ path: `${path}.version`, message: 'a release candidate must not be listed in the source' });
      const expected = `https://github.com/gamesbrainiac/golpo-releases/releases/download/v${parsed.name}/golpo-open-${parsed.name}.ipa`;
      if (entry.downloadURL !== expected) errors.push({ path: `${path}.downloadURL`, message: `must be ${expected} for version ${entry.version}` });
      if (previous !== null && parsed.code >= previous) errors.push({ path: `${path}.version`, message: 'versions must be listed newest first, each once' });
      previous = parsed.code;
    });
  });
  return errors;
}

function main(argv) {
  const args = argv.slice(2);
  let schemaFile = SCHEMA_FILE;
  const i = args.indexOf('--schema');
  if (i >= 0) schemaFile = args.splice(i, 2)[1];
  if (args.length !== 1 || !schemaFile) {
    process.stderr.write('usage: node validate.mjs <source.json> [--schema <file>]\n');
    return 2;
  }
  let source;
  try {
    source = JSON.parse(readFileSync(args[0], 'utf8'));
  } catch (e) {
    process.stderr.write(`$: cannot read source: ${e.message}\n`);
    return 1;
  }
  const errors = validateSource(source, JSON.parse(readFileSync(schemaFile, 'utf8')));
  for (const e of errors) process.stderr.write(`${e.path}: ${e.message}\n`);
  if (errors.length === 0) process.stdout.write('source valid\n');
  return errors.length === 0 ? 0 : 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) process.exit(main(process.argv));

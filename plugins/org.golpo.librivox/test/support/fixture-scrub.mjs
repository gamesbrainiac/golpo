// The scrub rules of design D12 for the debrid fixtures (task DBR-402), shared by
// test/fixtures-scrubbed.test.ts and the cucumber steps of the "Recorded provider fixtures" feature.
// A problem names the rule that failed; it never repeats the offending value (a real key must not
// reach a log), only its length.
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

export const PLACEHOLDER = 'TEST-KEY';
/** Field names that must hold no value in a fixture body (D12). */
export const FORBIDDEN_FIELDS = ['customer_id', 'email', 'auth_id'];

const VALUE = /[^&\s"'\\]*/.source;
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/;

/** Problems in one fixture file's text; each is `{ rule, detail }`. Empty when the file is clean. */
export function scrubProblems(text) {
  const problems = [];
  const add = (rule, detail) => problems.push({ rule, detail });
  for (const m of text.matchAll(new RegExp(`token=(${VALUE})`, 'gi'))) {
    if (m[1] !== PLACEHOLDER) add('token', `token= value of ${m[1].length} characters is not ${PLACEHOLDER}`);
    if (/^[A-Za-z0-9-]{20,}/.test(m[1])) add('token-run', `a run of ${/^[A-Za-z0-9-]*/.exec(m[1])[0].length} letters, digits or hyphens after token=`);
  }
  for (const m of text.matchAll(new RegExp(`api_?key=(${VALUE})`, 'gi'))) {
    if (m[1] !== PLACEHOLDER) add('apikey', `apikey= value of ${m[1].length} characters is not ${PLACEHOLDER}`);
  }
  for (const m of text.matchAll(/bearer\s+([^\s"'\\&]*)/gi)) {
    if (m[1] !== PLACEHOLDER) add('bearer', `Bearer value of ${m[1].length} characters is not ${PLACEHOLDER}`);
  }
  if (EMAIL.test(text)) add('email', 'an email address');
  let doc;
  try {
    doc = JSON.parse(text);
  } catch {
    add('json', 'not valid JSON');
    return problems;
  }
  const walk = (value, path) => {
    if (Array.isArray(value)) value.forEach((v, i) => walk(v, `${path}[${i}]`));
    else if (value !== null && typeof value === 'object') {
      for (const [k, v] of Object.entries(value)) {
        const filled = v !== null && v !== '' && typeof v !== 'object';
        if (FORBIDDEN_FIELDS.includes(k.toLowerCase()) && filled) add('field', `field ${k} has a value at ${path}`);
        walk(v, `${path}.${k}`);
      }
    }
  };
  walk(doc, '$');
  return problems;
}

/** Checks every `*.json` file of `dir`; returns `[{ file, rule, detail }]`. */
export function checkFixtureDir(dir) {
  const out = [];
  for (const file of readdirSync(dir).filter((f) => f.endsWith('.json')).sort()) {
    for (const p of scrubProblems(readFileSync(join(dir, file), 'utf8'))) out.push({ file, ...p });
  }
  return out;
}

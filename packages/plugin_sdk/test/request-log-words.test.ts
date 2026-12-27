// The words of the harness's request log are the words of the app's (packages/golpo_plugin_host/lib/src/logging/
// request_log.dart): purposes, stages, causes, field names and the bounds of an entry. This test reads that file and
// fails when either side changes a word without the other, so an author reads one language in the app's activity
// log and in the output of `golpo-plugin test`. (Same idea as policy/limits.json, which the Dart generator writes;
// the words of an entry are few, so they are read from the source here instead of through a generated file.)
// Outside the monorepo there is no Dart file to read and the test is skipped.
import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  NO_FIXTURE_CAUSE,
  REQUEST_CAUSES,
  REQUEST_ENTRY_FIELDS,
  REQUEST_ENTRY_VERSION,
  REQUEST_LOG_ADDRESS_CHARS,
  REQUEST_LOG_DETAIL_CHARS,
  REQUEST_LOG_MAX_ENTRIES,
  REQUEST_PURPOSES,
  REQUEST_STAGES,
} from '../src/harness/request-log.js';

const hostLib = new URL('../../golpo_plugin_host/lib/src/', import.meta.url);
const logFile = new URL('logging/request_log.dart', hostLib);
const policyFile = new URL('policy.dart', hostLib);
const present = existsSync(fileURLToPath(logFile)) && existsSync(fileURLToPath(policyFile));

/** The ids of an enum in the Dart file: `name('id')` entries between `enum <name> {` and its `;`. */
function enumIds(source: string, name: string): string[] {
  const start = source.indexOf(`enum ${name} {`);
  if (start < 0) throw new Error(`enum ${name} not found in request_log.dart`);
  const body = source.substring(start, source.indexOf(`const ${name}(`, start));
  return [...body.matchAll(/^\s*[a-zA-Z]+\('([^']+)'\)[,;]/gm)].map((m) => m[1] as string);
}

function causeWords(source: string): string[] {
  const start = source.indexOf('abstract final class RequestCause');
  const end = source.indexOf('\n}', start);
  return [...source.substring(start, end).matchAll(/static const \w+ = '([^']+)'/g)].map((m) => m[1] as string);
}

/** The field names of the table in the library comment: `/// | `name` | ...`. */
function documentedFields(source: string): string[] {
  const names: string[] = [];
  for (const line of source.split('\n')) {
    const m = /^\/\/\/ \| `([A-Za-z]+)`\s*\|/.exec(line);
    if (m !== null) names.push(m[1] as string);
  }
  return names;
}

function dartInt(source: string, name: string): number {
  const m = new RegExp(`const int ${name} = ([^;]+);`).exec(source);
  if (m === null) throw new Error(`${name} not found in policy.dart`);
  return Function(`return (${(m[1] as string).replace(/_/g, '')});`)() as number;
}

describe.skipIf(!present)('the request log words equal the app\'s', () => {
  const log = present ? readFileSync(logFile, 'utf8') : '';
  const policy = present ? readFileSync(policyFile, 'utf8') : '';

  it('the purposes', () => {
    expect([...REQUEST_PURPOSES]).toEqual(enumIds(log, 'RequestPurpose'));
  });

  it('the stages, in the app\'s order', () => {
    expect([...REQUEST_STAGES]).toEqual(enumIds(log, 'RequestStage'));
  });

  it('the causes the app names; the only extra word is the harness\'s own no-fixture', () => {
    expect(Object.values(REQUEST_CAUSES).sort()).toEqual(causeWords(log).sort());
    expect(NO_FIXTURE_CAUSE).toBe('no-fixture');
    expect(causeWords(log)).not.toContain(NO_FIXTURE_CAUSE);
  });

  it('every field the harness writes is a documented field, in the documented order, and the version is the app\'s', () => {
    const documented = documentedFields(log);
    const written = REQUEST_ENTRY_FIELDS.map((f) => documented.indexOf(f));
    expect(written).not.toContain(-1);
    expect(written).toEqual([...written].sort((a, b) => a - b));
    // The harness has no durations and no folding: these two are left out on purpose.
    expect(REQUEST_ENTRY_FIELDS).not.toContain('ms');
    expect(REQUEST_ENTRY_FIELDS).not.toContain('count');
    expect(new RegExp(`\\| \`v\`\\s*\\| ${REQUEST_ENTRY_VERSION};`).test(log)).toBe(true);
  });

  it('the bounds of an entry', () => {
    expect(REQUEST_LOG_MAX_ENTRIES).toBe(dartInt(policy, 'maxRequestLogEntriesPerPlugin'));
    expect(REQUEST_LOG_ADDRESS_CHARS).toBe(dartInt(policy, 'maxRequestLogAddressChars'));
    expect(REQUEST_LOG_DETAIL_CHARS).toBe(dartInt(policy, 'maxRequestLogDetailChars'));
  });
});

import { describe, expect, it } from 'vitest';
import {
  type ContractContext,
  type ContractResult,
  validateAccountSummary,
  validateAcquireResult,
  validateDetails,
  validateDownloadDescriptor,
  validateMetadataResult,
  validateProgressPull,
  validatePushResult,
  validateSearchResult,
  validateSignInResult,
  validateTextDownloadDescriptor,
  validateTextSearchResult,
} from '../src/contracts/index.js';
import { DomainAllowlist } from '../src/manifest/allowlist.js';
import { casesOf, loadVectors } from '../src/testing/vectors.js';

// The shared contract vectors (tools/plugin-fixtures/vectors/contracts.json) are produced by running the
// app's real validators (golpo_core) over the inputs; every case must give the same verdict here.
const vectors = loadVectors('contracts.json');
const cases = casesOf(vectors, 'cases');
const header = vectors.header['context'] as { now: string; allowlist: string[] };
const allowlist = DomainAllowlist.parse(header.allowlist);
const now = Date.parse(header.now);

/** `{"$repeat": [text, times]}` stands for a long string (vectors/README.md). */
function expand(v: unknown): unknown {
  if (Array.isArray(v)) return v.map(expand);
  if (typeof v === 'object' && v !== null) {
    const entries = Object.entries(v);
    if (entries.length === 1 && entries[0]?.[0] === '$repeat') {
      const [text, times] = entries[0][1] as [string, number];
      return text.repeat(times);
    }
    return Object.fromEntries(entries.map(([k, x]) => [k, expand(x)]));
  }
  return v;
}

type Run = (input: unknown, context: ContractContext, options: Record<string, unknown>) => ContractResult<unknown>;

const RUNS: Readonly<Record<string, Run>> = {
  search: (i, c) => validateSearchResult(i, c),
  details: (i, c, o) => validateDetails(i, c, o['expectedId'] as string | undefined),
  metadata: (i, c) => validateMetadataResult(i, c),
  download: (i, c) => validateDownloadDescriptor(i, c),
  account: (i) => validateAccountSummary(i),
  'sign-in': (i) => validateSignInResult(i),
  acquire: (i) => validateAcquireResult(i),
  'progress-pull': (i, c) => validateProgressPull(i, c),
  'progress-push': (i, _c, o) => validatePushResult(i, o['pushedCount'] as number),
  texts: (i, c) => validateTextSearchResult(i, c),
  'text-download': (i, c, o) => validateTextDownloadDescriptor(i, c, o['requested'] as 'epub' | 'mobi' | 'txt' | undefined),
};

/** The verdict as the vector file writes it. */
function verdict(result: ContractResult<unknown>): unknown {
  return result.ok
    ? { ok: true, value: result.value, issues: result.issues, omitted: result.omitted }
    : { ok: false, reason: result.rejection.reason, path: result.rejection.path, faultReason: result.rejection.faultReason };
}

describe('contract validators agree with the app (shared vectors contracts.json)', () => {
  let consumed = 0;

  it.each(cases.map((c) => [c.name, c] as const))('%s', (_name, c) => {
    const run = RUNS[c['contract'] as string];
    if (run === undefined) throw new Error(`${c.name}: unknown contract ${String(c['contract'])}`);
    const options = (c['options'] ?? {}) as Record<string, unknown>;
    const context: ContractContext = { allowlist, now, coverUrlsMustBeAllowlisted: options['coverUrlsMustBeAllowlisted'] === true, itemTagsAllowed: options['itemTagsAllowed'] === true };
    const result = run(expand(c['input']), context, options);
    consumed++;
    expect(JSON.parse(JSON.stringify(verdict(result)))).toEqual(c['expected']);
  });

  it('consumed every case of the file, for every contract it names', () => {
    expect(consumed).toBe(cases.length);
    expect(new Set(cases.map((c) => c['contract']))).toEqual(new Set(Object.keys(RUNS)));
    expect(cases.length).toBeGreaterThanOrEqual(300);
  });
});

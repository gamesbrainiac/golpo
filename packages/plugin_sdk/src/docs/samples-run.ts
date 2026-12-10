// Runs a `run` sample: bundles it with the real bundler, loads the bundle in the real harness engine through the mock
// host (the manifest and the fixtures the sample names; the network is never used), calls the entry point the docs
// state with the arguments the docs state, and compares what comes back with what the docs say.
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { bundlePlugin } from '../bundler/bundle.js';
import { FixtureError } from '../harness/fixtures.js';
import { PluginFault } from '../harness/index.js';
import { IncompatibleApiError, type ManifestJson, MockHost } from '../harness/mock-host.js';
import type { Sample } from './samples-extract.js';
import { sampleText } from './samples-types.js';

/** One sample's run problem. `index` is the 0-based code line it belongs to, or undefined for the sample as a whole. */
export interface RunProblem {
  readonly index?: number;
  /** Put the problem at the place the docs state the expectation, not at the code. */
  readonly atExpectation?: boolean;
  readonly message: string;
}

/** A sample that takes longer than this (the harness has its own limits too) is stopped and fails. */
export const SAMPLE_TIME_CAP_MS = 60_000;

/** Key order does not matter in JSON; `undefined` is `null` (a call that returns nothing has no JSON result). */
function canonical(value: unknown): string {
  const norm = (v: unknown): unknown => {
    if (v === undefined) return null;
    if (Array.isArray(v)) return v.map(norm);
    if (typeof v === 'object' && v !== null) {
      return Object.fromEntries(Object.entries(v).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0)).map(([k, x]) => [k, norm(x)]));
    }
    return v;
  };
  return JSON.stringify(norm(value));
}

/** What a failed call looks like in the docs' `json error` block: the plugin's error, or the fault the host makes of it. */
function errorOf(fault: PluginFault): { code: string; reason?: string; detail?: string } {
  const thrown = fault.thrown;
  if (fault.reason === 'exception' && thrown?.origin !== undefined && thrown.code !== undefined) {
    return { code: thrown.code, ...(thrown.reason === undefined ? {} : { reason: thrown.reason }) };
  }
  return { code: 'plugin-fault', reason: fault.reason, detail: fault.detail };
}

/** The error as the docs write it: `reason` only when there is one. */
const errorShape = (code: string, reason: string | undefined): { code: string; reason?: string } => (reason === undefined ? { code } : { code, reason });

async function withTimeCap<T>(work: Promise<T>): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const cap = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`the sample did not finish within ${SAMPLE_TIME_CAP_MS / 1000} s`)), SAMPLE_TIME_CAP_MS);
  });
  try {
    return await Promise.race([work, cap]);
  } finally {
    clearTimeout(timer);
  }
}

function manifestOf(sample: Sample): ManifestJson {
  const { context } = sample;
  if (context.manifest !== undefined) return context.manifest as ManifestJson;
  return {
    id: 'org.example.docs-sample',
    apiVersion: context.apiVersion,
    capabilities: context.capabilities,
    permissions: { network: context.network, secureStorage: context.secureStorage },
  };
}

export async function runSample(sample: Sample): Promise<RunProblem[]> {
  const expectation = sample.expectation;
  const entry = sample.entry;
  if (expectation === undefined || entry === undefined) return [{ message: 'a run sample needs an entry point and an expected result' }];
  const dir = mkdtempSync(join(tmpdir(), 'golpo-docs-sample-'));
  try {
    const file = join(dir, 'src', `index.${sample.lang}`);
    mkdirSync(join(dir, 'src'));
    const { text, offset } = sampleText(sample);
    writeFileSync(file, `${text}\n`);

    const bundled = await bundlePlugin({ projectDir: dir, entry: file });
    if (bundled.code === undefined || bundled.problems.length > 0) {
      return bundled.problems.map((p) => {
        const at = (p.line ?? 1) - 1 - offset;
        return { ...(at >= 0 ? { index: Math.min(at, Math.max(0, sample.lines.length - 1)) } : {}), message: `${p.code}: ${p.message}` };
      });
    }

    const host = new MockHost({
      manifest: manifestOf(sample),
      ...(sample.fixtures === undefined ? { fixtures: [] } : { fixturesDir: sample.fixtures }),
    });
    const engine = await host.load(bundled.code, { entryPoints: [entry] });
    let actual: { ok: true; value: unknown } | { ok: false; error: ReturnType<typeof errorOf> };
    try {
      actual = await withTimeCap(engine.call(entry, expectation.args).then(
        (value) => ({ ok: true as const, value }),
        (e: unknown) => {
          if (e instanceof PluginFault) return { ok: false as const, error: errorOf(e) };
          throw e;
        },
      ));
    } finally {
      await engine.dispose();
    }
    const problems: RunProblem[] = [];
    try {
      host.assertNoUnmatched();
    } catch (e) {
      if (!(e instanceof Error)) throw e;
      problems.push({ message: `the sample made a request no fixture answers (the network is never used): ${e.message.split('\n')[0] ?? ''}` });
    }
    const wanted = expectation.outcome;
    if (wanted.kind === 'output') {
      if (!actual.ok) {
        problems.push({ atExpectation: true, message: `expected the output ${canonical(wanted.value)} but the call failed with ${canonical(actual.error)}` });
      } else if (canonical(actual.value) !== canonical(wanted.value)) {
        problems.push({ atExpectation: true, message: `expected the output ${canonical(wanted.value)} but got ${canonical(actual.value)}` });
      }
    } else if (actual.ok) {
      problems.push({ atExpectation: true, message: `expected the error ${canonical(errorShape(wanted.code, wanted.reason))} but the call returned ${canonical(actual.value)}` });
    } else if (actual.error.code !== wanted.code || (wanted.reason !== undefined && actual.error.reason !== wanted.reason)) {
      problems.push({
        atExpectation: true,
        message: `expected the error ${canonical(errorShape(wanted.code, wanted.reason))} but got ${canonical(errorShape(actual.error.code, actual.error.reason))}${actual.error.detail === undefined || actual.error.detail === '' ? '' : ` (${actual.error.detail})`}`,
      });
    }
    return problems;
  } catch (e) {
    if (e instanceof PluginFault && e.reason === 'missing-entry-point') {
      return [{ message: `the sample does not export the entry point "${entry}" (unknown entry point)` }];
    }
    if (e instanceof PluginFault) return [{ message: `the sample failed to load: ${e.message}` }];
    if (e instanceof FixtureError || e instanceof IncompatibleApiError) return [{ message: e.message }];
    return [{ message: (e as Error).message }];
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

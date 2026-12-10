import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { getLimits, LIMIT_KEYS, LIMITS_FILE, LimitsError, parseLimits } from '../src/policy/limits.js';

const text = readFileSync(LIMITS_FILE, 'utf8');
const doc = JSON.parse(text) as { format: number; limits: Record<string, Record<string, unknown>> };

function group(copy: typeof doc, name: string): Record<string, unknown> {
  const found = copy.limits[name];
  if (found === undefined) throw new Error(`no group ${name}`);
  return found;
}

function mutated(change: (copy: typeof doc) => void): string {
  const copy = structuredClone(doc);
  change(copy);
  return JSON.stringify(copy);
}

describe('policy/limits.json loader', () => {
  it('loads the packaged file with typed values', () => {
    const limits = getLimits();
    expect(limits.fetch.fetchMaxResponseBytes).toBe(10 * 1024 * 1024);
    expect(limits.manifest.idMinLength).toBe(3);
    expect(limits.watchdog.pluginCallDeadlinesMs['signIn']).toBe(120000);
  });

  it('finds every key the SDK uses in the file', () => {
    for (const [group, keys] of Object.entries(LIMIT_KEYS)) {
      for (const key of keys) {
        expect(doc.limits[group], `group ${group}`).toHaveProperty(key);
      }
    }
    const limits = getLimits();
    for (const [group, keys] of Object.entries(LIMIT_KEYS)) {
      for (const key of keys) {
        const value = (limits as unknown as Record<string, Record<string, unknown>>)[group]?.[key];
        expect(Number.isSafeInteger(value), `${group}.${key}`).toBe(true);
      }
    }
  });

  it('rejects an unknown format number', () => {
    expect(() => parseLimits(mutated((c) => void (c.format = 2)))).toThrow(/unsupported format 2/);
    expect(() => parseLimits(mutated((c) => void ((c as { format: unknown }).format = '1')))).toThrow(LimitsError);
  });

  it('rejects a missing key, naming it and the regenerate command', () => {
    const broken = mutated((c) => void delete c.limits['fetch']?.['fetchMaxRedirects']);
    expect(() => parseLimits(broken)).toThrow(/"fetch\.fetchMaxRedirects" is missing.*export_limits\.dart/);
  });

  it('rejects a missing group, a non-integer value and bad JSON', () => {
    expect(() => parseLimits(mutated((c) => void delete c.limits['storage']))).toThrow(/group "storage" is missing/);
    expect(() => parseLimits(mutated((c) => void (group(c, 'icon')['maxIconBytes'] = 1.5)))).toThrow(
      /icon\.maxIconBytes is not an integer/,
    );
    expect(() => parseLimits(mutated((c) => void (group(c, 'icon')['maxIconBytes'] = '9')))).toThrow(LimitsError);
    expect(() => parseLimits('{')).toThrow(/not valid JSON/);
    expect(() => parseLimits('[]')).toThrow(LimitsError);
  });
});

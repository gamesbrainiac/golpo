import { afterEach, describe, expect, it, vi } from 'vitest';
import { budgetOf, ciPerformanceAllowance, isCiEnvironment, onCi } from './support/performance-budget.mjs';

describe('the CI allowance helper', () => {
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it('is exactly 50 percent', () => {
    expect(ciPerformanceAllowance).toBe(1.5);
  });

  it('returns the reference when CI is unset', () => {
    vi.stubEnv('CI', undefined);
    expect(onCi()).toBe(false);
    expect(budgetOf(50)).toBe(50);
  });

  it('multiplies the reference by 1.5 when CI=true', () => {
    vi.stubEnv('CI', 'true');
    expect(onCi()).toBe(true);
    expect(budgetOf(50)).toBe(75);
    expect(budgetOf(500)).toBe(750);
  });

  it('returns the reference for CI=false, CI=0 and an empty CI', () => {
    for (const value of ['false', 'FALSE', '0', '', ' ']) {
      vi.stubEnv('CI', value);
      expect(onCi(), JSON.stringify(value)).toBe(false);
      expect(budgetOf(50), JSON.stringify(value)).toBe(50);
    }
  });

  it('reads any other non-empty value as CI', () => {
    expect(isCiEnvironment({ CI: '1' })).toBe(true);
    expect(isCiEnvironment({ CI: 'yes' })).toBe(true);
    expect(isCiEnvironment({})).toBe(false);
  });
});

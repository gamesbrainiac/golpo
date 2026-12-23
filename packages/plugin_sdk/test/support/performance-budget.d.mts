export const ciPerformanceAllowance: number;
export function isCiEnvironment(env: Record<string, string | undefined>): boolean;
export function onCi(): boolean;
export function budgetOf(reference: number): number;

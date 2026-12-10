// The conformance suite (REF-114): `golpo-plugin test --conformance` and its API.
export { CONFORMANCE_CONFIG_FILE, CONFORMANCE_CONFIG_FORMAT, ConformanceConfigError, loadConformanceConfig, parseConformanceConfig } from './config.js';
export type { ConformanceConfig, ErrorScenario, ExpectedError } from './config.js';
export { CAPABILITY_ENTRY_POINTS, PLUGIN_ERROR_CODES, PLUGIN_REASONS } from './core.js';
export { formatReport, reportJson } from './report.js';
export { referencedHostMembers, runConformance } from './suite.js';
export type { ConformanceOptions, PluginUnderTest } from './suite.js';
export type { CheckResult, CheckStatus, ConformanceReport } from './types.js';

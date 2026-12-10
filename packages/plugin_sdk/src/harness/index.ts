// Public API of the harness engine (REF-111). Later harness tasks (mock host,
// fixtures, conformance) add their exports here.
export { checkEngineIdentity, EngineLoadError, EXPECTED_IDENTITY } from './engine-wasm.js';
export type { EngineIdentity } from './engine-wasm.js';
export { ENGINE_WORKER_STACK_MB, HarnessEngine, HostCallRejection, PluginFault } from './engine.js';
export type { HarnessEngineOptions, HarnessLogEntry, HostCallError, PluginFaultReason, PluginThrown } from './engine.js';

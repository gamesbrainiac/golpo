// Public API of the harness engine.
export { checkEngineIdentity, EngineLoadError, EXPECTED_IDENTITY } from './engine-wasm.js';
export type { EngineIdentity } from './engine-wasm.js';
export { ENGINE_WORKER_STACK_MB, HarnessEngine, HostCallRejection, PluginFault } from './engine.js';
export type { HarnessEngineOptions, HarnessLogEntry, HostCallError, PluginFaultReason, PluginThrown } from './engine.js';
export { checkFirstUrl, checkRedirectTarget, parseUrlShape } from './fetch-url.js';
export type { RequestUrl, UrlRefusal } from './fetch-url.js';
export { FAILURE_REASONS, FIXTURE_FORMAT, FixtureError, formatFixtureFile, loadFixtureDir, parseFixtureFile } from './fixtures.js';
export type { Fixture, FixtureRequest, FixtureResponse } from './fixtures.js';
export {
  FetchFailure,
  MOCK_FETCH_MEMBERS,
  MockFetch,
  nodeTransport,
  RecordModeError,
  recordModeRequested,
  UnmatchedRequestError,
} from './mock-fetch.js';
export type { HopRequest, HopResponse, LiveTransport, MockFetchOptions, RecordEvent, RecordOptions, UnmatchedRequest } from './mock-fetch.js';
export { REDACTED, Redactor } from './redact.js';
export { classifyAddress, vetAddresses } from './address-policy.js';
export type { AddressCategory } from './address-policy.js';
export { MOCK_CLOCK_START_MS, MockClock, systemClock } from './clock.js';
export type { Clock } from './clock.js';
export { hostJsonText } from './host-json.js';
export { grantHostMembers, HOST_API_MEMBERS, IncompatibleApiError, MockHost, signInCallbackUrl } from './mock-host.js';
export type { GrantFacts, HostApiMember, HostCallRecord, HostGrant, HostMemberKind, ManifestJson, MockHostOptions } from './mock-host.js';
export { FakeCrypto, secureRandomBytes } from './mock-crypto.js';
export type { RandomBytesSource } from './mock-crypto.js';
export { MockLog } from './mock-log.js';
export { isSafePreparingProvider, judgePreparingDetail, PREPARING_STAGES, preparingAllowed } from './preparing.js';
export type { PreparingDetail, PreparingRules, PreparingVerdict } from './preparing.js';
export type { LogLevel, MockLogEntry } from './mock-log.js';
export { FakeSecureStorage, FakeSettings, FakeStorage } from './mock-stores.js';
export type { SecureStoreState, SettingDeclaration } from './mock-stores.js';
export { vettedTransport } from './vetted-transport.js';
export type { Resolver } from './vetted-transport.js';
export { LIVE_CONFIG_FORMAT, LiveConfigError, liveSignInCallback, liveTransport, parseLiveConfig } from './live-transport.js';
export type { LiveOptions, LiveTarget } from './live-transport.js';
export {
  MockRequestLog,
  NO_FIXTURE_CAUSE,
  REQUEST_CAUSES,
  REQUEST_ENTRY_FIELDS,
  REQUEST_ENTRY_VERSION,
  REQUEST_PURPOSES,
  REQUEST_STAGES,
  requestLine,
  requestMessage,
} from './request-log.js';
export type { MockRequestEntry, NearestFixture, RequestFacts, RequestPurpose, RequestStage } from './request-log.js';

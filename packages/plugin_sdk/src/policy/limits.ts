// The plugin limits, read from policy/limits.json.
//
// The JSON is generated from packages/golpo_plugin_host/lib/src/policy.dart by
// `fvm dart run tool/export_limits.dart` (run in packages/golpo_plugin_host)
// and shipped inside the npm package, so the validator and the harness work
// offline. Never edit it by hand: `npm run check:policy` fails when it differs
// from what the generator writes now.
//
// Only the limits the SDK uses are listed in LIMIT_KEYS. A key missing from
// the file, a non-integer value or an unknown `format` makes loading throw.
import { readFileSync } from 'node:fs';

/** The `format` number of limits.json this SDK understands. */
export const LIMITS_FORMAT = 1;

/** Every limit the SDK reads, by group. Add a name here before using it. */
export const LIMIT_KEYS = {
  manifest: [
    'maxManifestBytes',
    'maxManifestDepth',
    'maxNetworkPatterns',
    'maxSignInDomains',
    'idMinLength',
    'idMaxLength',
    'nameMaxLength',
    'descriptionMaxLength',
    'authorNameMaxLength',
    'settingLabelMaxLength',
    'settingKeyMaxLength',
    'maxSettings',
    'maxOptions',
    'optionValueMaxLength',
    'stringDefaultMaxLength',
    'secretSettingMaxChars',
    'maxSafeInteger',
  ],
  package: [
    'maxPackageBytes',
    'maxSignatureBytes',
    'maxArchiveBytes',
    'maxArchiveEntries',
    'maxEntryNameBytes',
    'maxPackageFileNameLength',
  ],
  icon: ['maxIconBytes'],
  sandbox: [
    'maxPluginValueBytes',
    'maxPluginValueDepth',
    'maxPluginValueItems',
    'pluginHeapLimitBytes',
    'pluginStackLimitBytes',
    'maxHostCallsInFlight',
    'pluginMaxJobsPerRun',
    'maxWorkerErrorChars',
  ],
  watchdog: ['pluginCpuBudgetMs', 'pluginCallDeadlineMs', 'pluginLoadDeadlineMs'],
  fetch: [
    'fetchMaxResponseBytes',
    'fetchMaxRedirects',
    'fetchDeadlineMs',
    'fetchMaxConcurrent',
    'fetchMaxUrlLength',
    'fetchMaxRequestHeaders',
    'fetchMaxRequestHeaderBytes',
    'fetchMaxUserAgentChars',
    'fetchMaxResolvedAddresses',
    'fetchMaxResponseHeaderBytes',
  ],
  storage: ['pluginStorageQuotaBytes', 'storageEntryOverheadBytes', 'maxStorageKeyChars', 'maxStorageEntries'],
  secureStorage: ['maxSecureStorageEntries', 'maxSecureStorageValueBytes', 'maxSecureStorageKeyChars', 'secureStorageLockedRetryAfterSeconds'],
  crypto: ['maxCryptoRandomBytes', 'maxCryptoHashInputBytes'],
  logs: ['maxLogMessageChars', 'maxLogFieldsChars', 'maxLogEntriesPerCall', 'maxLogEntriesPerPlugin', 'maxPluginErrorMessageChars', 'maxPluginRetryAfterSeconds', 'maxPreparingProviderChars'],
  signIn: ['signInMaxUrlChars'],
  contracts: [
    'maxSafeInteger',
    'maxSearchItems',
    'maxMetadataCandidates',
    'maxProgressEntries',
    'maxChapters',
    'maxPeople',
    'maxAcquireMethods',
    'maxItemTags',
    'itemTagMaxLength',
    'idMaxLength',
    'pageTokenMaxLength',
    'titleMaxLength',
    'personNameMaxLength',
    'descriptionMaxLength',
    'publisherMaxLength',
    'seriesNameMaxLength',
    'chapterTitleMaxLength',
    'displayNameMaxLength',
    'languageMaxLength',
    'rawLengthFactor',
    'urlMaxLength',
    'maxDurationSeconds',
    'maxSeriesPosition',
    'maxCredits',
    'minYear',
    'maxYear',
    'maxClockSkewMs',
    'maxReportedIssues',
    'timestampMaxLength',
    'maxBase64Chars',
    'maxDownloadFiles',
    'maxDownloadBytes',
    'maxDownloadHeaders',
    'downloadHeaderNameMaxLength',
    'downloadHeaderValueMaxLength',
    'mimeTypeMaxLength',
    'descriptorRefreshMarginMs',
    'maxTextSearchItems',
    'maxTextFormatEntries',
    'textFormatLabelMaxLength',
    'maxTextDownloadBytes',
  ],
} as const;

type Keys = typeof LIMIT_KEYS;
type GroupName = keyof Keys;

/** The typed limits: every group of LIMIT_KEYS, each key a safe integer. */
export type Limits = {
  readonly [G in GroupName]: { readonly [K in Keys[G][number]]: number };
} & {
  readonly watchdog: { readonly pluginCallDeadlinesMs: Readonly<Record<string, number>> };
};

export class LimitsError extends Error {
  override readonly name = 'LimitsError';
}

function fail(message: string): never {
  throw new LimitsError(
    `policy/limits.json: ${message}; regenerate with \`cd packages/golpo_plugin_host && fvm dart run tool/export_limits.dart\``,
  );
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function integer(path: string, value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value)) {
    return fail(`${path} is not an integer`);
  }
  return value;
}

/** Parses and checks the text of limits.json. Throws LimitsError. */
export function parseLimits(text: string): Limits {
  let doc: unknown;
  try {
    doc = JSON.parse(text);
  } catch {
    return fail('not valid JSON');
  }
  if (!isRecord(doc)) return fail('top level is not an object');
  if (doc['format'] !== LIMITS_FORMAT) {
    return fail(`unsupported format ${JSON.stringify(doc['format'])} (this SDK reads format ${LIMITS_FORMAT})`);
  }
  const groups = doc['limits'];
  if (!isRecord(groups)) return fail('"limits" is missing or not an object');

  const out: Record<string, Record<string, unknown>> = {};
  for (const [group, keys] of Object.entries(LIMIT_KEYS)) {
    const source = groups[group];
    if (!isRecord(source)) return fail(`group "${group}" is missing`);
    const target: Record<string, unknown> = {};
    for (const key of keys) {
      if (!(key in source)) return fail(`"${group}.${key}" is missing`);
      target[key] = integer(`${group}.${key}`, source[key]);
    }
    out[group] = target;
  }
  const watchdog = groups['watchdog'] as Record<string, unknown>;
  const deadlines = watchdog['pluginCallDeadlinesMs'];
  if (!isRecord(deadlines)) return fail('"watchdog.pluginCallDeadlinesMs" is missing');
  const target = out['watchdog'] as Record<string, unknown>;
  target['pluginCallDeadlinesMs'] = Object.fromEntries(
    Object.entries(deadlines).map(([name, value]) => [name, integer(`watchdog.pluginCallDeadlinesMs.${name}`, value)]),
  );
  return out as unknown as Limits;
}

/** The packaged file; the same relative path works from src/ and from dist/. */
export const LIMITS_FILE = new URL('../../policy/limits.json', import.meta.url);

let cached: Limits | undefined;

/** The SDK's limits, loaded once from the packaged policy/limits.json. */
export function getLimits(): Limits {
  cached ??= parseLimits(readFileSync(LIMITS_FILE, 'utf8'));
  return cached;
}

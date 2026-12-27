/// The table of every public limit, for the machine-readable export
/// (`tool/export_limits.dart` writes it to `policy/limits.json`; the plugin
/// SDK reads that file). It names constants and holds no number of its own;
/// `test/policy_test.dart` fails when a constant of `policy.dart` or of a core
/// limit class is missing here.
library;

import 'dart:convert';

import 'package:golpo_core/golpo_core.dart';

import 'policy.dart';

/// Group name to limit name to value. Values are `int` (bytes, characters,
/// counts, seconds as the name says) or `Duration` (exported in
/// milliseconds), or a map of those for [pluginCallDeadlines].
const Map<String, Map<String, Object>> policyTable = {
  'sandbox': {
    'maxPluginValueBytes': maxPluginValueBytes,
    'maxPluginValueDepth': maxPluginValueDepth,
    'maxPluginValueItems': maxPluginValueItems,
    'pluginHeapLimitBytes': pluginHeapLimitBytes,
    'pluginStackLimitBytes': pluginStackLimitBytes,
    'maxHostCallsInFlight': maxHostCallsInFlight,
    'pluginMaxJobsPerRun': pluginMaxJobsPerRun,
    'maxWorkerErrorChars': maxWorkerErrorChars,
    'maxHostMemberChars': maxHostMemberChars,
    'maxHostMembers': maxHostMembers,
    'maxAsyncHostMembers': maxAsyncHostMembers,
    'maxEntryPointNameChars': maxEntryPointNameChars,
    'maxPluginErrorNameChars': maxPluginErrorNameChars,
    'maxPluginErrorCodeChars': maxPluginErrorCodeChars,
    'maxHostErrorMessageChars': maxHostErrorMessageChars,
  },
  'watchdog': {
    'pluginCpuBudget': pluginCpuBudget,
    'pluginWorkerExitGrace': pluginWorkerExitGrace,
    'pluginCallDeadline': pluginCallDeadline,
    'pluginCallDeadlines': pluginCallDeadlines,
    'pluginLoadDeadline': pluginLoadDeadline,
    'pluginCancelGrace': pluginCancelGrace,
    'pluginAbandonedWorkerKillDelay': pluginAbandonedWorkerKillDelay,
    'pluginMaxAbandonedWorkers': pluginMaxAbandonedWorkers,
    'pluginMaxQueuedCalls': pluginMaxQueuedCalls,
    'pluginQueueRetryAfterSeconds': pluginQueueRetryAfterSeconds,
    'pluginQueueWaitLimit': pluginQueueWaitLimit,
    'pluginUserWaitCap': pluginUserWaitCap,
    'pluginFaultSuspendThreshold': pluginFaultSuspendThreshold,
    'pluginFaultWindow': pluginFaultWindow,
    'pluginIdleUnloadAfter': pluginIdleUnloadAfter,
    'pluginMaxLoadedRuntimes': pluginMaxLoadedRuntimes,
  },
  'fetch': {
    'fetchMaxResponseBytes': fetchMaxResponseBytes,
    'fetchMaxRedirects': fetchMaxRedirects,
    'fetchDnsTimeout': fetchDnsTimeout,
    'fetchConnectTimeout': fetchConnectTimeout,
    'fetchResponseHeadTimeout': fetchResponseHeadTimeout,
    'fetchIdleTimeout': fetchIdleTimeout,
    'fetchDeadline': fetchDeadline,
    'fetchMaxConcurrent': fetchMaxConcurrent,
    'fetchMaxUrlLength': fetchMaxUrlLength,
    'fetchMaxRequestHeaders': fetchMaxRequestHeaders,
    'fetchMaxRequestHeaderBytes': fetchMaxRequestHeaderBytes,
    'fetchMaxResponseHeaderBytes': fetchMaxResponseHeaderBytes,
    'fetchMaxGzipHeaderBytes': fetchMaxGzipHeaderBytes,
    'fetchMaxResolvedAddresses': fetchMaxResolvedAddresses,
    'fetchMaxUserAgentChars': fetchMaxUserAgentChars,
    'fetchGzipInputSliceBytes': fetchGzipInputSliceBytes,
  },
  'cookies': {
    'cookieMaxNameValueBytes': cookieMaxNameValueBytes,
    'cookieMaxAttributeValueBytes': cookieMaxAttributeValueBytes,
    'cookieMaxAttributes': cookieMaxAttributes,
    'cookieMaxPerResponse': cookieMaxPerResponse,
    'cookieMaxPerHost': cookieMaxPerHost,
    'cookieMaxPerPlugin': cookieMaxPerPlugin,
    'cookieMaxBytesPerPlugin': cookieMaxBytesPerPlugin,
    'cookieEntryOverheadBytes': cookieEntryOverheadBytes,
    'cookieMaxLifetime': cookieMaxLifetime,
    'cookieSessionLifetime': cookieSessionLifetime,
    'cookieMaxHeaderBytes': cookieMaxHeaderBytes,
    'cookieLastAccessGranularity': cookieLastAccessGranularity,
    'cookieSetCookieSlackBytes': cookieSetCookieSlackBytes,
    'cookieMaxAgeClampSeconds': cookieMaxAgeClampSeconds,
  },
  'storage': {
    'pluginStorageQuotaBytes': pluginStorageQuotaBytes,
    'storageEntryOverheadBytes': storageEntryOverheadBytes,
    'maxStorageKeyChars': maxStorageKeyChars,
    'maxStorageEntries': maxStorageEntries,
  },
  'secureStorage': {
    'maxSecureStorageEntries': maxSecureStorageEntries,
    'maxSecureStorageValueBytes': maxSecureStorageValueBytes,
    'maxSecureStorageKeyChars': maxSecureStorageKeyChars,
    'secureStorageLockedRetryAfterSeconds':
        secureStorageLockedRetryAfterSeconds,
  },
  'crypto': {
    'maxCryptoRandomBytes': maxCryptoRandomBytes,
    'maxCryptoHashInputBytes': maxCryptoHashInputBytes,
  },
  'logs': {
    'maxLogMessageChars': maxLogMessageChars,
    'maxLogFieldsChars': maxLogFieldsChars,
    'maxLogEntriesPerCall': maxLogEntriesPerCall,
    'maxLogEntriesPerPlugin': maxLogEntriesPerPlugin,
    'maxLogBytesPerPlugin': maxLogBytesPerPlugin,
    'logRowOverheadBytes': logRowOverheadBytes,
    'maxBufferedLogEntries': maxBufferedLogEntries,
    'logFlushBatchEntries': logFlushBatchEntries,
    'logFlushDelay': logFlushDelay,
    'logQueryDefaultLimit': logQueryDefaultLimit,
    'maxPluginErrorMessageChars': maxPluginErrorMessageChars,
    'maxPluginRetryAfterSeconds': maxPluginRetryAfterSeconds,
    'maxPreparingProviderChars': maxPreparingProviderChars,
    'minRedactedSecretChars': minRedactedSecretChars,
    'maxRedactedSecretChars': maxRedactedSecretChars,
    'maxRedactedSecretsPerPlugin': maxRedactedSecretsPerPlugin,
    'maxRedactionPasses': maxRedactionPasses,
    'maxRedactionDepth': maxRedactionDepth,
    'redactionWorkPerChar': redactionWorkPerChar,
    'redactionNormalisedNameChars': redactionNormalisedNameChars,
    'redactionParamNameScanChars': redactionParamNameScanChars,
    'redactionUserinfoScanChars': redactionUserinfoScanChars,
    'redactionCookieNameMaxChars': redactionCookieNameMaxChars,
    'redactionCookieExpiresMaxChars': redactionCookieExpiresMaxChars,
    'redactionCookieMaxAgeMaxDigits': redactionCookieMaxAgeMaxDigits,
    'redactionCookieDomainMaxChars': redactionCookieDomainMaxChars,
    'redactionCookiePathMaxChars': redactionCookiePathMaxChars,
    'redactionMaxJsonLeaves': redactionMaxJsonLeaves,
    'redactionMaxJsonLeafDepth': redactionMaxJsonLeafDepth,
    'redactionJsonNameScanChars': redactionJsonNameScanChars,
    'redactionJsonSecretFactor': redactionJsonSecretFactor,
  },
  'package': {
    'maxPackageBytes': maxPackageBytes,
    'maxSignatureBytes': maxSignatureBytes,
    'maxArchiveBytes': maxArchiveBytes,
    'packageMaxRedirects': packageMaxRedirects,
    'releaseDocumentMaxBytes': releaseDocumentMaxBytes,
    'updateCheckIntervalSeconds': updateCheckIntervalSeconds,
    'updateValidatorMaxChars': updateValidatorMaxChars,
    'maxArchiveEntries': maxArchiveEntries,
    'maxEntryNameBytes': maxEntryNameBytes,
    'maxPackageFileNameLength': maxPackageFileNameLength,
    'archiveHeadBytes': archiveHeadBytes,
    'archiveDiagnosticNameBytes': archiveDiagnosticNameBytes,
    'archiveInflateInputSliceBytes': archiveInflateInputSliceBytes,
  },
  'manifest': {
    'maxManifestBytes': maxManifestBytes,
    'maxManifestDepth': maxManifestDepth,
    'maxNetworkPatterns': maxNetworkPatterns,
    'maxSignInDomains': maxSignInDomains,
    'idMinLength': ManifestLimits.idMinLength,
    'idMaxLength': ManifestLimits.idMaxLength,
    'nameMaxLength': ManifestLimits.nameMaxLength,
    'descriptionMaxLength': ManifestLimits.descriptionMaxLength,
    'authorNameMaxLength': ManifestLimits.authorNameMaxLength,
    'settingLabelMaxLength': ManifestLimits.settingLabelMaxLength,
    'settingKeyMaxLength': ManifestLimits.settingKeyMaxLength,
    'maxSettings': ManifestLimits.maxSettings,
    'maxOptions': ManifestLimits.maxOptions,
    'optionValueMaxLength': ManifestLimits.optionValueMaxLength,
    'stringDefaultMaxLength': ManifestLimits.stringDefaultMaxLength,
    'secretSettingMaxChars': ManifestLimits.secretSettingMaxChars,
    'maxSafeInteger': ManifestLimits.maxSafeInteger,
  },
  'contracts': {
    'maxSafeInteger': ContractLimits.maxSafeInteger,
    'maxSearchItems': ContractLimits.maxSearchItems,
    'maxMetadataCandidates': ContractLimits.maxMetadataCandidates,
    'maxProgressEntries': ContractLimits.maxProgressEntries,
    'maxChapters': ContractLimits.maxChapters,
    'maxPeople': ContractLimits.maxPeople,
    'maxAcquireMethods': ContractLimits.maxAcquireMethods,
    'idMaxLength': ContractLimits.idMaxLength,
    'pageTokenMaxLength': ContractLimits.pageTokenMaxLength,
    'titleMaxLength': ContractLimits.titleMaxLength,
    'personNameMaxLength': ContractLimits.personNameMaxLength,
    'descriptionMaxLength': ContractLimits.descriptionMaxLength,
    'publisherMaxLength': ContractLimits.publisherMaxLength,
    'seriesNameMaxLength': ContractLimits.seriesNameMaxLength,
    'chapterTitleMaxLength': ContractLimits.chapterTitleMaxLength,
    'displayNameMaxLength': ContractLimits.displayNameMaxLength,
    'languageMaxLength': ContractLimits.languageMaxLength,
    'rawLengthFactor': ContractLimits.rawLengthFactor,
    'urlMaxLength': ContractLimits.urlMaxLength,
    'maxDurationSeconds': ContractLimits.maxDurationSeconds,
    'maxSeriesPosition': ContractLimits.maxSeriesPosition,
    'maxCredits': ContractLimits.maxCredits,
    'minYear': ContractLimits.minYear,
    'maxYear': ContractLimits.maxYear,
    'maxClockSkew': ContractLimits.maxClockSkew,
    'maxReportedIssues': ContractLimits.maxReportedIssues,
    'timestampMaxLength': ContractLimits.timestampMaxLength,
    'maxBase64Chars': ContractLimits.maxBase64Chars,
    'maxDownloadFiles': ContractLimits.maxDownloadFiles,
    'maxDownloadBytes': ContractLimits.maxDownloadBytes,
    'maxDownloadHeaders': ContractLimits.maxDownloadHeaders,
    'downloadHeaderNameMaxLength': ContractLimits.downloadHeaderNameMaxLength,
    'downloadHeaderValueMaxLength': ContractLimits.downloadHeaderValueMaxLength,
    'mimeTypeMaxLength': ContractLimits.mimeTypeMaxLength,
    'descriptorRefreshMargin': ContractLimits.descriptorRefreshMargin,
    'maxTextSearchItems': ContractLimits.maxTextSearchItems,
    'maxTextFormatEntries': ContractLimits.maxTextFormatEntries,
    'textFormatLabelMaxLength': ContractLimits.textFormatLabelMaxLength,
    'maxTextDownloadBytes': ContractLimits.maxTextDownloadBytes,
  },
  'icon': {'maxIconBytes': maxIconBytes},
  'gateway': {
    'maxGatewayQueryChars': maxGatewayQueryChars,
    'maxGatewayMetadataTitleChars': maxGatewayMetadataTitleChars,
    'maxGatewayMetadataPersonChars': maxGatewayMetadataPersonChars,
    'gatewayDefaultBackoff': gatewayDefaultBackoff,
    'maxAttributedNameChars': maxAttributedNameChars,
    'progressSyncDefaultBackoff': progressSyncDefaultBackoff,
    'progressSyncMaxPullRounds': progressSyncMaxPullRounds,
    'maxTextDescriptorRefreshAttempts': maxTextDescriptorRefreshAttempts,
    'gatewayLoggedIssuePaths': gatewayLoggedIssuePaths,
    'maxGatewayLoggedWaits': maxGatewayLoggedWaits,
    'accountMinRefreshInterval': accountMinRefreshInterval,
    // The export holds integers only: the confidence as a percentage.
    'metadataAutoApplyConfidencePercent':
        (metadataAutoApplyConfidence * 100) ~/ 1,
    'enrichmentCoverMaxBytes': enrichmentCoverMaxBytes,
    'enrichmentCoverTimeout': enrichmentCoverTimeout,
  },
  'spendConfirmation': {
    'spendConfirmationLifetime': spendConfirmationLifetime,
    'spendConfirmationTokenBytes': spendConfirmationTokenBytes,
  },
  'creditLedger': {
    'creditLateBillingWindow': creditLateBillingWindow,
    'maxCreditAlertsPerPlugin': maxCreditAlertsPerPlugin,
  },
  'signIn': {
    'signInMaxUrlChars': signInMaxUrlChars,
    'signInMaxCallbackUrlChars': signInMaxCallbackUrlChars,
    'signInMaxCookieNames': signInMaxCookieNames,
    'signInMaxCookieNameChars': signInMaxCookieNameChars,
    'signInMaxCapturedCookies': signInMaxCapturedCookies,
  },
  'installer': {
    'installConsentTimeout': installConsentTimeout,
    'maxInstallOriginChars': maxInstallOriginChars,
    'maxInstallPathSegmentChars': maxInstallPathSegmentChars,
    'removeSignOutGrace': removeSignOutGrace,
    'maxBundledIndexBytes': maxBundledIndexBytes,
    'maxBundledPlugins': maxBundledPlugins,
    'maxBundledNameChars': maxBundledNameChars,
    'maxBundledDescriptionChars': maxBundledDescriptionChars,
    'maxFirstPartyKeysBytes': maxFirstPartyKeysBytes,
    'maxFirstPartyKeys': maxFirstPartyKeys,
    'maxRotationStatementBytes': maxRotationStatementBytes,
    'maxRotationChainLength': maxRotationChainLength,
    'maxRotationSequence': maxRotationSequence,
    'maxRetiredKeys': maxRetiredKeys,
    'maxRevocationListBytes': maxRevocationListBytes,
    'maxRevocationEntries': maxRevocationEntries,
    'maxRevokedVersionsPerPlugin': maxRevokedVersionsPerPlugin,
    'maxRevocationReasonLength': maxRevocationReasonLength,
    'maxRevocationSequence': maxRevocationSequence,
    'maxRevocationListDepth': maxRevocationListDepth,
  },
};

/// Version of the export's shape; bumped when keys are renamed or moved.
const int policyLimitsFormat = 1;

/// The table as deterministic JSON text (two-space indent, groups and names
/// in the order of [policyTable], newline at the end). A `Duration` limit
/// `name` is written as `nameMs`, in milliseconds; [pluginCallDeadlines] is
/// written as `pluginCallDeadlinesMs`, an object of milliseconds.
String policyLimitsJson() {
  Object? encode(Object? value) => switch (value) {
    final Duration d => d.inMilliseconds,
    final Map<String, Duration> m => {
      for (final e in m.entries) e.key: e.value.inMilliseconds,
    },
    _ => value,
  };
  final groups = <String, Object?>{
    for (final g in policyTable.entries)
      g.key: {
        for (final e in g.value.entries)
          if (e.value is Duration || e.value is Map<String, Duration>)
            '${e.key}Ms': encode(e.value)
          else
            e.key: e.value,
      },
  };
  final document = {'format': policyLimitsFormat, 'limits': groups};
  return '${const JsonEncoder.withIndent('  ').convert(document)}\n';
}

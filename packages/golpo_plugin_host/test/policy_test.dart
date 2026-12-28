/// The limits table (task PLG-217, design D17): every number the specs state
/// is checked against its constant, the constants are consistent with each
/// other, the C shim's defaults equal them, the language-neutral vectors'
/// `limits` headers equal them, the committed SDK export is current, and the
/// inline-limit check script catches a planted literal.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/native/golpo_qjs_bindings.g.dart'
    as native;
import 'package:golpo_plugin_host/src/policy_table.dart';
import 'package:test/test.dart';

const int _kb = 1024;
const int _mb = 1024 * 1024;

/// The package directory, whether the tests run from it or from the repo root
/// (`tools/test.sh` runs `dart test packages/golpo_plugin_host`).
final Directory _pkg = () {
  final cwd = Directory.current.absolute;
  final nested = Directory('${cwd.path}/packages/golpo_plugin_host');
  return nested.existsSync() ? nested : cwd;
}();

File _file(String relative) => File('${_pkg.path}/$relative');

Map<String, Object?> _vectorsHeader(String name) {
  final dir = Directory('${_pkg.path}/../../tools/plugin-fixtures/vectors');
  final doc = jsonDecode(
    File('${dir.path}/$name').readAsStringSync(),
  ) as Map<String, Object?>;
  return (doc['limits']! as Map).cast<String, Object?>();
}

void main() {
  group('values stated by the specs', () {
    test('plugin-sandbox: CPU time limit per call (2 seconds)', () {
      expect(pluginCpuBudget, const Duration(seconds: 2));
    });

    test('plugin-sandbox: wall-clock call duration (30 s, 120 s)', () {
      expect(pluginCallDeadline, const Duration(seconds: 30));
      expect(pluginCallDeadlines, {
        'acquire': const Duration(seconds: 120),
        'getDownload': const Duration(seconds: 120),
        'signIn': const Duration(seconds: 120),
      });
      expect(pluginCallDeadlineFor('search'), const Duration(seconds: 30));
      expect(pluginCallDeadlineFor('signIn'), const Duration(seconds: 120));
    });

    test(
      'plugin-sandbox: memory limit (64 MB heap), design D4 stack 512 KB',
      () {
        expect(pluginHeapLimitBytes, 64 * _mb);
        expect(pluginStackLimitBytes, 512 * _kb);
      },
    );

    test('plugin-sandbox: output size limit (2 MB, depth 32, 5,000 items)', () {
      expect(maxPluginValueBytes, 2 * _mb);
      expect(maxPluginValueDepth, 32);
      expect(maxPluginValueItems, 5000);
    });

    test('plugin-sandbox: crash containment (5 faults within 10 minutes)', () {
      expect(pluginFaultSuspendThreshold, 5);
      expect(pluginFaultWindow, const Duration(minutes: 10));
    });

    test('plugin-sandbox: concurrency per plugin (4 queued, 6th refused)', () {
      expect(pluginMaxQueuedCalls, 4);
    });

    test('plugin-sandbox: deterministic lifecycle (idle 5 min), design D4 '
        '(6 runtimes, 2 s grace)', () {
      expect(pluginIdleUnloadAfter, const Duration(minutes: 5));
      expect(pluginMaxLoadedRuntimes, 6);
      expect(pluginPlacePatience, const Duration(seconds: 3));
      expect(pluginWorkerExitGrace, const Duration(seconds: 2));
      expect(pluginCancelGrace, const Duration(seconds: 2));
    });

    test(
      'plugin-sandbox: per-plugin structured logs (1,000 entries, 512 KB)',
      () {
        expect(maxLogEntriesPerPlugin, 1000);
        expect(maxLogBytesPerPlugin, 512 * _kb);
      },
    );

    test('plugin-host-api: fetch limits (10 MB, 20 s, 6 concurrent)', () {
      expect(fetchMaxResponseBytes, 10 * _mb);
      expect(fetchDeadline, const Duration(seconds: 20));
      expect(fetchMaxConcurrent, 6);
    });

    test('plugin-host-api: fetch redirect safety (5 redirects)', () {
      expect(fetchMaxRedirects, 5);
    });

    test('plugin-host-api: plugin-set User-Agent (256 characters)', () {
      expect(fetchMaxUserAgentChars, 256);
    });

    test(
      'plugin-host-api: private key-value storage (1 MB, 256-char keys)',
      () {
        expect(pluginStorageQuotaBytes, 1 * _mb);
        expect(maxStorageKeyChars, 256);
      },
    );

    test('plugin-host-api: private secure storage (32 entries of 8 KB)', () {
      expect(maxSecureStorageEntries, 32);
      expect(maxSecureStorageValueBytes, 8 * _kb);
    });

    test('plugin-host-api: plugin message is not trusted as markup (200)', () {
      expect(maxPluginErrorMessageChars, 200);
    });

    test('plugin-host-api: rate limit honoured (60 s) and text back-off', () {
      expect(gatewayDefaultBackoff, const Duration(seconds: 60));
    });

    test(
      'plugin-host-api: text download descriptor (100 MB, 60 s refresh)',
      () {
        expect(ContractLimits.maxTextDownloadBytes, 100 * _mb);
        expect(
          ContractLimits.descriptorRefreshMargin,
          const Duration(seconds: 60),
        );
      },
    );

    test('plugin-host-api: metadata lookup (10 candidates)', () {
      expect(ContractLimits.maxMetadataCandidates, 10);
    });

    test('plugin-package: package layout (5 MB archive, 256 KB icon)', () {
      expect(maxPackageBytes, 5 * _mb);
      expect(maxIconBytes, 256 * _kb);
    });

    test('plugin-package: manifest (256 KB)', () {
      expect(maxManifestBytes, 256 * _kb);
    });

    test('plugin-package: manifest fields (id 3-100, name 40, description '
        '300, setting label 40)', () {
      expect(ManifestLimits.idMinLength, 3);
      expect(ManifestLimits.idMaxLength, 100);
      expect(ManifestLimits.nameMaxLength, 40);
      expect(ManifestLimits.descriptionMaxLength, 300);
      expect(ManifestLimits.settingLabelMaxLength, 40);
    });

    test('plugin-package: network allowlist and sign-in domains (64)', () {
      expect(DomainAllowlist.maxPatterns, 64);
      expect(maxNetworkPatterns, 64);
      expect(maxSignInDomains, 64);
    });
  });

  group('one definition per number', () {
    test('the 2^53 - 1 integer bound is the same everywhere', () {
      expect(ManifestLimits.maxSafeInteger, maxSafeInteger);
      expect(ContractLimits.maxSafeInteger, maxSafeInteger);
      expect(maxSafeInteger, 9007199254740991);
    });

    test('aliases follow what they name', () {
      expect(progressSyncDefaultBackoff, gatewayDefaultBackoff);
      expect(ContractLimits.minYear, 1000);
      expect(ContractLimits.maxYear, 2999);
    });
  });

  group('internal consistency', () {
    test('a per-entry size is not above the total it belongs to', () {
      expect(maxIconBytes, lessThanOrEqualTo(maxPackageBytes));
      expect(maxManifestBytes, lessThanOrEqualTo(maxPackageBytes));
      expect(maxSignatureBytes, lessThanOrEqualTo(maxPackageBytes));
      expect(maxArchiveBytes, greaterThan(maxPackageBytes));
      expect(maxSecureStorageValueBytes, lessThan(pluginStorageQuotaBytes));
      expect(maxLogMessageChars, lessThan(maxLogBytesPerPlugin));
      expect(maxLogFieldsChars, lessThan(maxLogBytesPerPlugin));
      expect(cookieMaxNameValueBytes, lessThan(cookieMaxBytesPerPlugin));
      expect(cookieMaxHeaderBytes, lessThan(cookieMaxBytesPerPlugin));
      expect(cookieMaxPerHost, lessThanOrEqualTo(cookieMaxPerPlugin));
      expect(maxLogEntriesPerCall, lessThan(maxLogEntriesPerPlugin));
      expect(logFlushBatchEntries, lessThan(maxBufferedLogEntries));
      expect(fetchMaxRequestHeaderBytes, lessThan(fetchMaxResponseBytes));
      expect(
        ContractLimits.descriptionMaxLength,
        lessThan(maxPluginValueBytes),
      );
      expect(maxRevokedVersionsPerPlugin, lessThan(maxRevocationEntries));
    });

    test('the unit cost of an entry fits its own quota', () {
      expect(storageEntryOverheadBytes, lessThan(pluginStorageQuotaBytes));
      expect(
        maxSecureStorageEntries * maxSecureStorageValueBytes,
        lessThan(pluginStorageQuotaBytes),
      );
      expect(maxStorageKeyChars, greaterThan(maxSecureStorageKeyChars));
      expect(maxBundledIndexBytes, lessThan(maxPackageBytes));
    });

    test('timeouts are ordered sensibly', () {
      // Each hop phase is below the overall fetch deadline.
      for (final phase in [
        fetchDnsTimeout,
        fetchConnectTimeout,
        fetchResponseHeadTimeout,
        fetchIdleTimeout,
      ]) {
        expect(phase, lessThan(fetchDeadline));
      }
      // A fetch finishes before the shortest call deadline it can sit in.
      expect(fetchDeadline, lessThan(pluginCallDeadline));
      // The CPU budget is part of, and below, a call's wall-clock deadline.
      expect(pluginCpuBudget, lessThan(pluginCallDeadline));
      // A stuck load never holds a caller longer than a stuck call would.
      expect(pluginLoadDeadline, lessThan(pluginCallDeadline));
      expect(pluginLoadDeadline, greaterThan(pluginCpuBudget));
      // Long entry points keep longer deadlines than the default.
      for (final d in pluginCallDeadlines.values) {
        expect(d, greaterThan(pluginCallDeadline));
      }
      expect(pluginQueueWaitLimit, lessThanOrEqualTo(pluginCallDeadline * 2));
      expect(pluginCancelGrace, lessThan(pluginAbandonedWorkerKillDelay));
      expect(
        pluginCallDeadlineFor('signIn') + removeSignOutGrace,
        lessThan(installConsentTimeout),
      );
      expect(cookieSessionLifetime, lessThan(cookieMaxLifetime));
      expect(spendConfirmationLifetime, lessThan(installConsentTimeout));
      expect(maxPluginRetryAfterSeconds, greaterThan(0));
    });

    test('worker bounds cover the shim bounds they check', () {
      expect(maxHostMembers - maxAsyncHostMembers, hostLogMembers.length);
      expect(maxWorkerErrorChars, greaterThan(maxPluginErrorMessageChars));
    });

    test('the bridge value limit versus the fetch cap is a known gap', () {
      // plugin-host-api spec: a fetch response may be 10 MB, but a value
      // crossing the sandbox boundary (plugin-sandbox spec, "Output size
      // limit") is at most 2 MB. A body above the bridge limit therefore
      // fetches fine on the host side and then fails to reach the plugin as
      // one value; the spec states both numbers and the host keeps them
      // unchanged. This expectation documents the gap; closing it is a spec
      // change, not a test change.
      expect(fetchMaxResponseBytes, greaterThan(maxPluginValueBytes));
      expect(fetchMaxResponseBytes ~/ maxPluginValueBytes, 5);
    });
  });

  group('native defaults equal the Dart constants', () {
    test('value limits of the serializer', () {
      expect(native.GOLPO_QJS_MAX_VALUE_BYTES, maxPluginValueBytes);
      expect(native.GOLPO_QJS_MAX_VALUE_DEPTH, maxPluginValueDepth);
      expect(native.GOLPO_QJS_MAX_VALUE_ITEMS, maxPluginValueItems);
      expect(native.GOLPO_QJS_MAX_ARGS_BYTES, maxPluginValueBytes);
    });

    test('host member and request limits', () {
      expect(native.GOLPO_QJS_MAX_HOST_PENDING, maxHostCallsInFlight);
      expect(native.GOLPO_QJS_MAX_HOST_NAME_BYTES, maxHostMemberChars);
      expect(native.GOLPO_QJS_MAX_HOST_MEMBERS, maxHostMembers);
    });

    test('heap and stack are passed at creation and inside the C bounds', () {
      // The C shim has no default heap or stack: Dart passes both at
      // sandbox creation (QuickJsSandbox.create's defaults read these
      // constants); the header only states the accepted range.
      final header = _file('native/golpo_qjs.h').readAsStringSync();
      int bound(String name) {
        final m = RegExp('#define $name \\(\\(size_t\\)(\\d+) << (\\d+)\\)')
            .firstMatch(header)!;
        return int.parse(m.group(1)!) << int.parse(m.group(2)!);
      }

      expect(
        pluginHeapLimitBytes,
        greaterThanOrEqualTo(bound('GOLPO_QJS_MIN_MEMORY_LIMIT')),
      );
      expect(
        pluginHeapLimitBytes,
        lessThanOrEqualTo(bound('GOLPO_QJS_MAX_MEMORY_LIMIT')),
      );
      expect(
        pluginStackLimitBytes,
        greaterThanOrEqualTo(bound('GOLPO_QJS_MIN_STACK_SIZE')),
      );
      expect(
        pluginStackLimitBytes,
        lessThanOrEqualTo(bound('GOLPO_QJS_MAX_STACK_SIZE')),
      );
    });
  });

  group('language-neutral vectors', () {
    test('manifest.json limits header equals the constants', () {
      expect(_vectorsHeader('manifest.json'), {
        'manifestMaxBytes': maxManifestBytes,
        'manifestMaxDepth': maxManifestDepth,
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
        'maxNetworkPatterns': maxNetworkPatterns,
        'maxSignInDomains': maxSignInDomains,
        'maxSafeInteger': maxSafeInteger,
      });
    });

    test('package.json limits header equals the constants', () {
      expect(_vectorsHeader('package.json'), {
        'maxPackageBytes': maxPackageBytes,
        'maxManifestBytes': maxManifestBytes,
        'maxIconBytes': maxIconBytes,
        'maxSignatureBytes': maxSignatureBytes,
        'maxArchiveBytes': maxArchiveBytes,
        'maxArchiveEntries': maxArchiveEntries,
        'maxEntryNameBytes': maxEntryNameBytes,
        'maxPackageFileNameLength': maxPackageFileNameLength,
      });
    });
  });

  group('the table and its SDK export', () {
    test('every constant of policy.dart and of the core limit classes is '
        'in the table', () {
      final inTable = {for (final g in policyTable.values) ...g.keys};
      final policy = _file('lib/src/policy.dart').readAsStringSync();
      final declared = RegExp(
        r'^const (?:int|Duration|Map<String, Duration>) (\w+) =',
        multiLine: true,
      ).allMatches(policy).map((m) => m.group(1)!);
      expect(declared, isNotEmpty);
      for (final name in declared) {
        expect(inTable, contains(name), reason: '$name is not in the table');
      }
      for (final entry in {
        '${_pkg.path}/../golpo_core/lib/src/plugins/manifest_validators.dart':
            'ManifestLimits',
        '${_pkg.path}/../golpo_core/lib/src/plugins/contracts/contract_limits.dart':
            'ContractLimits',
      }.entries) {
        final source = File(entry.key).readAsStringSync();
        final body = RegExp(
          'abstract final class ${entry.value} \\{(.*?)\\n\\}',
          dotAll: true,
        ).firstMatch(source)!.group(1)!;
        for (final m in RegExp(r'static const (\w+) =').allMatches(body)) {
          expect(
            policyTable[entry.value == 'ManifestLimits'
                ? 'manifest'
                : 'contracts'],
            contains(m.group(1)),
            reason: '${entry.value}.${m.group(1)} is not in the table',
          );
        }
      }
    });

    test('no limit name appears in two groups of one table', () {
      final seen = <String>{};
      for (final g in policyTable.entries) {
        for (final name in g.value.keys) {
          if (g.key == 'manifest' || g.key == 'contracts') continue;
          expect(seen.add(name), isTrue, reason: 'duplicate $name');
        }
      }
    });

    test('policy/limits.json is current (regenerate with `fvm dart run '
        'tool/export_limits.dart`)', () {
      final committed = _file('policy/limits.json').readAsStringSync();
      expect(committed, policyLimitsJson());
      // The SDK ships the same bytes (REF-105).
      expect(
        File('${_pkg.path}/../plugin_sdk/policy/limits.json')
            .readAsStringSync(),
        committed,
      );
      final doc = jsonDecode(committed) as Map<String, Object?>;
      expect(doc['format'], policyLimitsFormat);
      final limits = doc['limits']! as Map<String, Object?>;
      expect(limits['sandbox'], containsPair('maxPluginValueBytes', 2 * _mb));
      expect(limits['watchdog'], containsPair('pluginCpuBudgetMs', 2000));
      expect((limits['watchdog']! as Map)['pluginCallDeadlinesMs'], {
        'acquire': 120000,
        'getDownload': 120000,
        'signIn': 120000,
      });
    });
  });

  group('tool/check_no_inline_limits.sh', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('inline-limits-'));
    tearDown(() => dir.deleteSync(recursive: true));

    ProcessResult run(String source) {
      File('${dir.path}/sample.dart').writeAsStringSync(source);
      return Process.runSync('bash', [
        '${_pkg.path}/tool/check_no_inline_limits.sh',
        dir.path,
      ]);
    }

    test('passes on the tree', () {
      final r = Process.runSync('bash', [
        '${_pkg.path}/tool/check_no_inline_limits.sh',
      ]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    });

    test('catches a planted integer literal and reports file and line', () {
      final r = run('void f() {\n  final cap = 4096;\n}\n');
      expect(r.exitCode, 1);
      expect(r.stdout, contains('sample.dart:2:'));
    });

    test('catches a Duration with a literal argument', () {
      final r = run('const d = Duration(seconds: 5);\n');
      expect(r.exitCode, 1);
      expect(r.stdout, contains('sample.dart:1:'));
    });

    test('catches a small literal in a max constant', () {
      final r = run('const int maxKeys = 4;\n');
      expect(r.exitCode, 1);
    });

    test('ignores comments, strings and policy references', () {
      final r = run(
        "// 4096 bytes\nconst name = 'ed25519 4096';\n"
        'const int maxKeys = maxPluginValueBytes;\n'
        'final d = Duration(seconds: seconds);\n',
      );
      expect(r.exitCode, 0, reason: '${r.stdout}');
    });

    test('accepts an opt-out with a reason and refuses one without', () {
      expect(
        run('const port = 443; // not-a-limit: the HTTPS port\n').exitCode,
        0,
      );
      expect(
        run('// not-a-limit: the HTTPS port\nconst port = 443;\n').exitCode,
        0,
      );
      expect(run('const port = 443; // not-a-limit:\n').exitCode, 1);
    });
  });
}

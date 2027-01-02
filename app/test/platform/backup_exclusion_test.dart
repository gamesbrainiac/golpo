// Device-backup exclusions (add-library design decision 16, task 1.19).
// Android: the two rule files are parsed. iOS has no plist key for this (it is
// a per-directory resource value), so what is asserted is the channel call
// with a fake; that the flag is really set is only observable on a device.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/downloads/downloads_options.dart';
import 'package:golpo/platform/storage/backup_exclusion.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/backup_rules.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android rules', () {
    final sections = BackupRules.sections();
    final required = {
      'file/${ImportLayout.booksDirectory}',
      'file/${ImportLayout.coversDirectory}',
      'file/${TextIngestLayout.textsDirectory}',
      'file/$downloadsDirectoryName',
      'file/${LibraryDeleter.pendingDirectory}',
      'file/$speechDataDirectoryName',
      'file/$heardWordsDirectoryName',
    };

    test('the required set is what the app lists for iOS too', () {
      expect(required, {for (final d in backupExcludedDirectories) 'file/$d'});
    });

    for (final entry in sections.entries) {
      test('${entry.key} excludes the audio, cover and download paths', () {
        expect(entry.value, containsAll(required));
      });
      test('${entry.key} keeps the secure-storage excludes', () {
        expect(
          entry.value,
          containsAll([
            for (final f in BackupRules.secureFiles) 'sharedpref/$f',
          ]),
        );
      });
      test('${entry.key} excludes nothing that must stay backed up', () {
        for (final rule in entry.value) {
          final lower = rule.toLowerCase();
          expect(lower, isNot(contains('sqlite')), reason: rule);
          expect(lower, isNot(contains('database')), reason: rule);
          expect(lower, isNot(contains('plugins')), reason: rule);
          expect(rule, isNot(startsWith('file/.')), reason: rule);
          expect(
            rule == 'file/' || rule.endsWith('/.') || rule == 'file/.',
            isFalse,
            reason: 'never the whole files domain: $rule',
          );
        }
        // Only the files domain's named directories and the secure prefs.
        for (final rule in entry.value) {
          expect(
            rule.startsWith('sharedpref/FlutterSecure') ||
                // Whether this device can listen (locate-by-listening D6).
                rule == 'sharedpref/golpo_listening.xml' ||
                required.contains(rule),
            isTrue,
            reason: 'unexpected exclude $rule',
          );
        }
      });
    }

    test('the database file name is not under any excluded directory', () {
      expect(AppStorageRoot.databaseFileName, isNot(contains('/')));
      for (final d in backupExcludedDirectories) {
        expect(AppStorageRoot.databaseFileName, isNot(startsWith('$d/')));
      }
    });
  });

  group('iOS channel', () {
    const channel = MethodChannel(ChannelBackupExclusion.channelName);
    final calls = <MethodCall>[];
    late Future<Object?> Function(MethodCall) answer;

    setUp(() {
      calls.clear();
      answer = (_) async => backupExcludedDirectories.length;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) {
            calls.add(call);
            return answer(call);
          });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('applying under a root asks for every directory, absolute', () async {
      // path_provider is not mocked: use the seam, not resolve().
      await applyBackupExclusion('/root/support', ChannelBackupExclusion());
      expect(calls.single.method, 'exclude');
      expect((calls.single.arguments as Map)['paths'], [
        '/root/support/Books',
        '/root/support/Covers',
        '/root/support/Texts',
        '/root/support/Downloads',
        '/root/support/PendingDelete',
        '/root/support/SpeechData',
        '/root/support/HeardWords',
      ]);
    });

    test('a repeated start repeats the call (the flag can be lost)', () async {
      final e = ChannelBackupExclusion();
      await applyBackupExclusion('/r', e);
      await applyBackupExclusion('/r', e);
      expect(calls, hasLength(2));
    });

    test('a channel error never throws', () async {
      answer = (_) async => throw PlatformException(code: 'other');
      await applyBackupExclusion('/r', ChannelBackupExclusion());
      expect(calls, hasLength(1));
    });

    test('no exclusion off iOS', () {
      expect(platformBackupExclusion(), isNull);
    });
  });
}

// The app's own update check on the answers of the release structure test
// (add-open-distribution task 2.13): the fake releases API of
// tools/release/test/updater-compat.test.mjs writes its `releases/latest`
// answers to tools/release/test/updater-compat/ and this test feeds the same
// files to the real UpdateChecker, release parsing and version comparison.
// It also checks the asset names the app builds for a download against the
// assets of those answers. No network.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/release_version.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo/features/updates/update_download.dart';

import '../../support/update_check_harness.dart';

const _dir = '../tools/release/test/updater-compat';

void main() {
  final manifest = (jsonDecode(
    File('$_dir/cases.json').readAsStringSync(),
  ) as List).cast<Map<String, Object?>>();

  Uint8List answerOf(Map<String, Object?> c) =>
      File('$_dir/${c['file']}').readAsBytesSync();

  Future<UpdateCheckState> check(Uint8List body, int code, String installed) {
    final transport = FakeReleasesTransport([
      if (code == 200) ok(body) else status(code),
    ]);
    return testChecker(
      transport: transport,
      settings: MemorySettingsStore(),
      clock: FakeClock(),
      installed: installed,
    ).check();
  }

  test('the manifest has every case of the Node test', () {
    expect(manifest.length, greaterThanOrEqualTo(9));
  });

  for (final c in manifest) {
    test('${c['name']}: the update check says ${c['app']}', () async {
      final state = await check(
        answerOf(c),
        c['status']! as int,
        c['installed']! as String,
      );
      final text = switch (state) {
        UpdateAvailable(:final version) => 'available:${version.name}',
        UpToDate() => 'upToDate',
        NoReleaseYet() => 'noRelease',
        _ => state.runtimeType.toString(),
      };
      expect(text, c['app']);
    });

    if (c['status'] == 200) {
      test('${c['name']}: the assets of the answer are the ones the app '
          'builds download names from', () {
        final doc =
            jsonDecode(utf8.decode(answerOf(c))) as Map<String, Object?>;
        final version = ReleaseVersion.tryParseTag(doc['tag_name']! as String)!;
        final names = [
          for (final a in (doc['assets']! as List).cast<Map<String, Object?>>())
            a['name']! as String,
        ];
        final wanted = [
          for (final abi in [...updateAbis, updateUniversalAbi])
            updateAssetName(version, abi),
        ];
        expect(
          wanted.every(names.contains),
          c['appAssetsPresent'],
          reason: 'wanted $wanted, answer has $names',
        );
      });
    }
  }

  group('a document that must never be offered, whatever the tool says', () {
    final good = manifest.firstWhere((c) => c['name'] == 'stable-releases');

    Future<UpdateCheckState> with_(Map<String, Object?> changes) async {
      final doc =
          jsonDecode(utf8.decode(answerOf(good))) as Map<String, Object?>;
      return check(
        Uint8List.fromList(utf8.encode(jsonEncode({...doc, ...changes}))),
        200,
        '1.4.0',
      );
    }

    test('a draft', () async {
      expect(await with_({'draft': true}), isA<UpToDate>());
    });

    test('a pre-release', () async {
      expect(await with_({'prerelease': true}), isA<UpToDate>());
    });

    test('a release-candidate tag marked as a stable release', () async {
      expect(await with_({'tag_name': 'v1.6.0-rc.1'}), isA<UpToDate>());
    });
  });
}

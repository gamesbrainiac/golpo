@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_share.dart';
import 'package:golpo/platform/share/share_service.dart';

import '../../support/backup_harness.dart';

void main() {
  test(
    'bookmarks go through the share service as a text file in the cache',
    () async {
      final dir = Directory.systemTemp.createTempSync('golpo-bm-share-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final staging = ShareStaging(() async => '${dir.path}/golpo-share');
      final service = FakeShareService();
      final share = ShareServiceBookmarkShare(service, staging);

      expect(share.available, isTrue);
      await share.shareText('Dune\n\n5:00 - Opening\n', subject: 'Dune');

      expect(service.shared, hasLength(1));
      final (path, mime, subject) = service.shared.single;
      expect(mime, 'text/plain');
      expect(subject, 'Dune');
      expect(path, startsWith('${dir.path}/golpo-share/'));
      expect(File(path).readAsStringSync(), 'Dune\n\n5:00 - Opening\n');

      // The next start (or share) removes what was left in the cache.
      await staging.sweep();
      expect(File(path).existsSync(), isFalse);
    },
  );

  test('export stays disabled where the share service is unavailable', () {
    final share = ShareServiceBookmarkShare(
      FakeShareService(available: false),
      ShareStaging(() async => '/unused'),
    );
    expect(share.available, isFalse);
  });
}

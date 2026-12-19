@Tags(['bookmarks'])
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/playback_backup_device.dart';

void main() {
  late PlaybackBackupDevice a;
  late PlaybackBackupDevice b;

  setUp(() {
    a = PlaybackBackupDevice();
    b = PlaybackBackupDevice();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  group('export', () {
    test('writes bookmarks and global settings, versioned', () async {
      await a.book('x');
      await a.mark('x', 5000, note: 'quote', created: 42);
      await a.mark('x', 1000, kind: BookmarkKind.automatic);
      await a.settings.setSkipBack(const Duration(seconds: 30));
      final out = await a.registry[bookmarksBackupSectionId]!.export(
        BackupExportContext(
          createdAt: DateTime.utc(2026),
          formatVersion: backupFormatVersion,
        ),
      );
      expect(out.json, {
        'bookmarks': [
          {
            'bookId': 'x',
            'positionMs': 1000,
            'createdAtMs': 1000,
            'kind': 'automatic',
            'note': null,
          },
          {
            'bookId': 'x',
            'positionMs': 5000,
            'createdAtMs': 42,
            'kind': 'manual',
            'note': 'quote',
          },
        ],
      });
      final settings = await a.registry[playbackSettingsBackupSectionId]!
          .export(
            BackupExportContext(
              createdAt: DateTime.utc(2026),
              formatVersion: backupFormatVersion,
            ),
          );
      expect(settings.json, {
        'settings': {'skipBackSeconds': '30'},
      });
      expect(a.registry[bookmarksBackupSectionId]!.version, 1);
    });
  });

  group('restore', () {
    test('replace round trip: bookmarks and settings come back', () async {
      await a.book('x');
      await a.mark('x', 5000, note: 'quote');
      await a.mark('x', 1000, kind: BookmarkKind.automatic);
      await a.settings.setSkipBack(const Duration(seconds: 30));
      final backup = await a.export();
      await b.book('x');
      await b.mark('x', 9, note: 'old');
      await b.settings.setSkipBack(const Duration(seconds: 10));

      final result = await b.import(backup, BackupImportMode.replace);

      expect(result.restoredSections, containsAll(['bookmarks', 'playback']));
      expect(await b.marks('x'), ['1000/automatic/-', '5000/manual/quote']);
      expect(await b.settings.skipBack(), const Duration(seconds: 30));
    });

    test('merge into an empty library restores a new book fully', () async {
      await a.book('x');
      await a.mark('x', 5000, note: 'quote');
      await a.settings.setSkipForward(const Duration(seconds: 45));
      final backup = await a.export();

      final result = await b.import(backup, BackupImportMode.merge);

      expect(result.restoredBookIds, ['x']);
      expect(await b.marks('x'), ['5000/manual/quote']);
      expect(await b.settings.skipForward(), const Duration(seconds: 45));
    });

    test('merge keeps what the library holds and adds no duplicate', () async {
      await a.book('x');
      await a.book('y');
      await a.mark('x', 5000, note: 'quote');
      await a.mark('y', 7000);
      await a.mark('y', 7000); // a duplicate inside the backup itself
      await a.settings.setSkipBack(const Duration(seconds: 30));
      await a.settings.setSkipForward(const Duration(seconds: 45));
      final backup = await a.export();
      await b.book('x');
      await b.mark('x', 1, note: 'mine');
      await b.settings.setSkipBack(const Duration(seconds: 10));

      final result = await b.import(backup, BackupImportMode.merge);

      expect(result.restoredBookIds, ['y']);
      expect(await b.marks('x'), ['1/manual/mine']); // book kept as it is
      expect(await b.marks('y'), ['7000/manual/-']);
      expect(await b.settings.skipBack(), const Duration(seconds: 10));
      expect(await b.settings.skipForward(), const Duration(seconds: 45));
      // The backup's bookmark of x is left out: the library kept book x.
      expect(
        result.notices.singleWhere((n) => n.sectionId == 'bookmarks').message,
        startsWith('1 bookmark was left out'),
      );
    });

    test('a book restored as File missing keeps its bookmarks', () async {
      await a.book('lost');
      await a.mark('lost', 5000, note: 'quote');
      final backup = await a.export();

      final result = await b.import(backup, BackupImportMode.merge);

      expect(result.missingBookIds, ['lost']);
      expect(await b.marks('lost'), ['5000/manual/quote']);
    });

    test('bookmarks of a book the backup did not restore are dropped and '
        'counted', () async {
      await a.book('x');
      await a.mark('x', 5000);
      // A section document naming a book that is not in the library.
      final crafted = await a.export(
        sections: PlaybackBackupDevice.crafted({
          'bookmarks': {
            'bookmarks': [
              _entry('x', 5000),
              _entry('ghost', 1),
              _entry('ghost', 2),
            ],
          },
        }),
      );

      final result = await b.import(crafted, BackupImportMode.merge);

      expect(await b.marks('x'), ['5000/manual/-']);
      expect(await b.marks('ghost'), isEmpty);
      final notice = result.notices.singleWhere(
        (n) => n.sectionId == 'bookmarks',
      );
      expect(notice.kind, BackupImportNoticeKind.sectionNote);
      expect(notice.message, startsWith('2 bookmarks'));
    });

    test('unknown fields and unreadable entries are ignored', () async {
      await a.book('x');
      final crafted = await a.export(
        sections: PlaybackBackupDevice.crafted({
          'bookmarks': {
            'bookmarks': [
              {..._entry('x', 5000), 'colour': 'red'},
              {'bookId': 'x', 'positionMs': 'soon'},
              'junk',
            ],
          },
        }),
      );

      final result = await b.import(crafted, BackupImportMode.merge);

      expect(await b.marks('x'), ['5000/manual/-']);
      expect(
        result.notices.singleWhere((n) => n.sectionId == 'bookmarks').message,
        startsWith('2 unreadable'),
      );
    });

    test('the automatic cap holds after restore; manual ones stay', () async {
      await a.book('x');
      for (var i = 0; i < 25; i++) {
        await a.mark(
          'x',
          i * 1000,
          kind: BookmarkKind.automatic,
          created: 1000 + i,
        );
      }
      await a.mark('x', 99000, note: 'keep', created: 1);
      final backup = await a.export();

      await b.import(backup, BackupImportMode.merge);

      final kept = await b.store.list('x');
      final auto = kept.where((m) => m.kind == BookmarkKind.automatic);
      expect(auto, hasLength(BookmarkService.maxAutomatic));
      expect(auto.map((m) => m.positionMs).first, 5000); // oldest 5 pruned
      expect(kept.where((m) => m.isManual), hasLength(1));
    });

    test('device-specific and unknown settings are not restored', () async {
      await a.book('x');
      final crafted = await a.export(
        sections: PlaybackBackupDevice.crafted({
          'playback': {
            'settings': {
              'notificationPermissionAsked': '1',
              'futureSetting': 'v',
              'volumeBoost': '1',
              'autoPlayNext': 7, // not text
            },
          },
        }),
      );

      await b.import(crafted, BackupImportMode.merge);

      expect(await b.settings.all(), {'volumeBoost': '1'});
    });

    test('an unknown section is skipped with a notice', () async {
      await a.book('x');
      final backup = await a.export();
      final registry = a.registry; // knows both
      final result = await b.import(
        backup,
        BackupImportMode.merge,
        registry: BackupSectionRegistry(), // knows neither
      );
      expect(registry.sections, hasLength(2));
      expect(
        result.notices
            .where(
              (n) => n.kind == BackupImportNoticeKind.unknownSectionSkipped,
            )
            .map((n) => n.sectionId),
        unorderedEquals(['bookmarks', 'playback']),
      );
      expect(result.restoredBookIds, ['x']);
    });

    test('a malformed bookmarks section fails alone; the core is restored; '
        'settings still apply', () async {
      await a.book('x');
      await a.settings.setSkipBack(const Duration(seconds: 30));
      final crafted = await a.export(
        sections: PlaybackBackupDevice.crafted({
          'bookmarks': 'not a document',
          'playback': {
            'settings': {'skipBackSeconds': '30'},
          },
        }),
      );

      final result = await b.import(crafted, BackupImportMode.merge);

      expect(result.restoredBookIds, ['x']);
      expect(result.skippedSections.map((s) => s.id), ['bookmarks']);
      expect(result.restoredSections, contains('playback'));
      expect(await b.settings.skipBack(), const Duration(seconds: 30));
    });
  });
}

Map<String, Object?> _entry(String book, int position) => {
  'bookId': book,
  'positionMs': position,
  'createdAtMs': 1000,
  'kind': 'manual',
  'note': null,
};

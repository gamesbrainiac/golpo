// Integration journey of linked books on iOS (add-library task 2.31, design
// L11): play, check, find again and delete a book whose file Golpo does not
// own.
//
// Journey "ios-linked-playback" of `make e2e-ios` (docs/device-tests.md), on a
// simulator:
//
//   make e2e-ios ONLY=ios-linked-playback
//
// Real there: the bookmarks, the Swift side, the import, the database, the
// screens and SOUND: the files are opened and played by the real player, at
// volume zero. Not real: the system's document picker (the journey starts
// right below it, see support/ios_link_world.dart), audio focus and the media
// notification.
//
//   1. a linked book plays, and access to its file is held,
//   2. a linked folder plays from its first file into the second; the first
//      book's access was given back when this one was loaded,
//   3. the first file is renamed and moved: the book still plays,
//   4. the file is deleted: "File missing"; "Find the file" links another copy
//      and keeps the position, the bookmark and the chapters,
//   5. the same for the folder,
//   6. the book is deleted while it is loaded: the person's file stays, the
//      bookmark is gone and nothing holds access,
//   7. the app ends while a book plays: nothing holds access.
//
// The log has a line starting with `LINKED` for each step.
//
// The host runs the same steps against a stand-in for the Swift side and a
// scripted player: test/platform/ios_linked_playback_journey_test.dart.
//
// What only an iPhone proves: files outside the app's own folder (there, iOS
// refuses a file without access; a simulator does not), iCloud Drive, playing
// on with the screen locked, and access after a restart of the phone.
@Tags(['library-import'])
@Timeout(Duration(seconds: 180))
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart' show Key, debugPrint, listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/library_availability_providers.dart';
import 'package:golpo/features/library/open_book.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/audio/linked_files_player.dart';
import 'package:golpo_core/golpo_core.dart';

import '../test/support/import_harness.dart';
import '../test/support/library_reveal.dart';
import '../test/support/relocate_harness.dart' show openRowActions;
import 'e2e/environment.dart';
import 'support/ios_link_world.dart';
import 'support/muted_player.dart';
import 'support/plugin_world.dart' show until;

/// How long each file of the folder lasts.
const _partLength = Duration(seconds: 6);

/// A silent WAV file (8 kHz, 16 bit, mono).
Uint8List _silence(Duration length) {
  const rate = 8000;
  final bytes = length.inSeconds * rate * 2;
  final wav = ByteData(44 + bytes);
  void text(int at, String s) {
    for (var i = 0; i < 4; i++) {
      wav.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  wav.setUint32(4, 36 + bytes, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  wav
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  wav.setUint32(40, bytes, Endian.little);
  return wav.buffer.asUint8List();
}

void _saw(String what) => debugPrint('LINKED $what');

/// [hostPlayer] and [hostClock] stand in for the real player and time.
void main({
  AudioPlayerPort Function(WidgetTester tester)? hostPlayer,
  Clock Function(WidgetTester tester)? hostClock,
}) {
  testWidgets('a linked book plays, is found again and is deleted on iOS', (
    tester,
  ) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final work = Directory.systemTemp.createTempSync('golpo-linked-');
    addTearDown(() => work.deleteSync(recursive: true));
    final storage = Directory('${work.path}/Storage')..createSync();
    final files = Directory('${work.path}/Files')..createSync();
    final original = File(fixturePath('chapters.m4b')).readAsBytesSync();
    final book = File('${files.path}/Hobbit.m4b')..writeAsBytesSync(original);
    void writeAlbum(Directory folder) {
      folder.createSync();
      for (final name in ['01.wav', '02.wav']) {
        File('${folder.path}/$name').writeAsBytesSync(_silence(_partLength));
      }
    }

    final album = Directory('${files.path}/Album');
    writeAlbum(album);

    final clock = hostClock?.call(tester) ?? const SystemClock();
    final world = IosLinkWorld(tester, storage);
    // Made where the app makes it, so the app's end disposes it.
    Future<void> open() => world.open(
      replacing: [
        audioBackendProvider.overrideWith((ref) {
          final backend = JustAudioBackend(
            createPlayer: () => LinkedFilesPlayer(
              hostPlayer?.call(tester) ??
                  MutedPlayer(JustAudioPlayerPort(android: false)),
            ),
            configureSession: () async {},
            clock: clock,
          );
          ref.onDispose(() => unawaited(backend.dispose()));
          return backend;
        }),
        playbackClockProvider.overrideWithValue(clock),
        audioSessionPortProvider.overrideWithValue(null),
        mediaSessionConnectorProvider.overrideWithValue((_) async => null),
      ],
    );

    PlaybackEngine engine() =>
        appContainer(tester).read(playbackEngineProvider).requireValue;
    PlaybackState state() => engine().state;
    Future<int> held() => world.real(heldAccess);
    Future<Set<String>> kept() async => {
      for (final g in await world.real(world.access.persistedGrants)) g.uri,
    };
    Future<BookDetails> named(String title) async =>
        (await world.books()).firstWhere((b) => b.book.title == title);

    Future<void> closePlayer() async {
      final close = find.byKey(playerCloseKey);
      if (close.evaluate().isEmpty) return;
      await tester.tap(close);
      await until(tester, 'the player closes', () => close.evaluate().isEmpty);
      await tester.pumpAndSettle();
    }

    // The tile in the library, not the title in the mini player.
    Finder rowOf(String title) => find
        .descendant(of: find.byType(BookRow), matching: find.text(title))
        .hitTestable();

    /// [action] of the menu of the row [title].
    Future<void> choose(Key action, String title) async {
      await openRowActions(tester, title);
      await tester.ensureVisible(find.byKey(action));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(action));
    }

    /// Taps the row [title] and waits until its sound moves.
    Future<void> play(String title) async {
      final id = (await named(title)).book.id;
      final row = rowOf(title);
      await until(tester, 'the row $title', () => row.evaluate().isNotEmpty);
      await revealInLibrary(tester, row);
      await tester.tap(row);
      var from = Duration.zero;
      var seen = '';
      await until(tester, '"$title" starts', () {
        from = state().position;
        final now = '${state().status.name} at $from';
        if (now != seen) debugPrint('  $title: ${seen = now}');
        return state().bookId == id && state().status == PlaybackStatus.playing;
      });
      await until(tester, '"$title" moves', () => state().position > from);
      expect(state().error, isNull);
    }

    Future<void> pause() async {
      unawaited(engine().pause());
      await until(
        tester,
        'it is paused',
        () => state().status == PlaybackStatus.paused,
      );
      await closePlayer();
    }

    Future<int> savedAt(String bookId) => world.real(() async {
      final store = await appContainer(tester)
          .read(playbackStoreProvider.future);
      return (await store.load(bookId))!.positionMs;
    });

    await open();
    await world.add(importChooseFilesKey, book.path);
    await world.add(importChooseFolderKey, album.path);
    final hobbit = await named('The Hobbit');
    final hobbitId = hobbit.book.id;
    final hobbitGrant = hobbit.files.single.link!.grantUri;
    final albumId = (await named('Album')).book.id;
    final albumGrant = (await named('Album')).files.first.link!.grantUri;
    expect(await held(), 0, reason: 'the import gave everything back');

    // ---- 1. play
    await play('The Hobbit');
    expect(state().chapterCount, 3);
    expect(await held(), 1);
    await pause();
    expect(await held(), 1, reason: 'a paused book can go on');
    _saw('played: the linked file plays, access is held once');

    // ---- 2. a folder, across a change of file
    await play('Album');
    expect(await held(), 1, reason: 'the first book gave its access back');
    unawaited(engine().seek(_partLength - const Duration(seconds: 1)));
    await until(
      tester,
      'the second file plays',
      () =>
          state().status == PlaybackStatus.playing &&
          state().position > _partLength + const Duration(milliseconds: 300),
    );
    expect(await held(), 1);
    await pause();
    _saw('next file: the folder plays on into its second file, held once');

    // ---- 3. renamed and moved
    Directory('${files.path}/Elsewhere').createSync();
    final moved = book.renameSync('${files.path}/Elsewhere/Hobbit (1937).m4b');
    await play('The Hobbit');
    await pause();
    _saw('moved: the renamed file still plays');

    // ---- 4. deleted, then found again
    unawaited(engine().seek(const Duration(milliseconds: 1200)));
    await until(
      tester,
      'the position',
      () => (state().position.inMilliseconds - 1200).abs() < 100,
    );
    await world.real(() async {
      final bookmarks = await appContainer(tester)
          .read(bookmarkServiceProvider.future);
      await bookmarks.add(hobbitId, 2000, note: 'Dwarves');
    });
    await play('Album'); // lets go of the file
    await pause();
    moved.deleteSync();
    final before = await savedAt(hobbitId);
    expect(before, closeTo(1200, 100));
    await revealInLibrary(tester, rowOf('The Hobbit'));
    await tester.tap(rowOf('The Hobbit'));
    await until(
      tester,
      'the "File missing" dialog',
      () => find.byKey(missingFileDialogKey).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('File missing'), findsWidgets);
    _saw('missing: the deleted file is reported');

    final copy = File('${files.path}/Hobbit.m4b')..writeAsBytesSync(original);
    world.picker.chosen = copy.path;
    await tester.tap(find.byKey(missingFileLocateKey));
    await until(
      tester,
      'the book is linked again',
      () async => !(await kept()).contains(hobbitGrant),
    );
    world.clearMessages();
    await tester.pumpAndSettle();
    final again = await named('The Hobbit');
    expect(again.book.id, hobbitId);
    expect(
      [for (final c in again.chapters) c.title],
      [for (final c in hobbit.chapters) c.title],
    );
    expect(await savedAt(hobbitId), before);
    final notes = await world.real(
      () => DriftBookmarkStore(world.db).list(hobbitId),
    );
    expect(notes.map((b) => b.note), contains('Dwarves'));
    expect(await kept(), {again.files.single.link!.grantUri, albumGrant});
    await play('The Hobbit');
    // Three seconds are soon over: the next play starts from the beginning.
    unawaited(engine().seek(Duration.zero));
    await pause();
    _saw('found: another copy plays; position, bookmark and chapters are kept');

    // ---- 5. the folder is found again
    final albumAt = await savedAt(albumId);
    album.deleteSync(recursive: true);
    await world.real(() async {
      final availability = await appContainer(tester)
          .read(libraryAvailabilityProvider.future);
      expect(
        (await availability.checkBook(albumId))!.status,
        AvailabilityStatus.missing,
      );
    });
    await tester.pumpAndSettle();
    final newAlbum = Directory('${files.path}/Music');
    writeAlbum(newAlbum);
    world.picker.chosen = newAlbum.path;
    await choose(rowLocateKey, 'Album');
    await until(
      tester,
      'the folder is linked again',
      () async => !(await kept()).contains(albumGrant),
    );
    world.clearMessages();
    await tester.pumpAndSettle();
    expect(await savedAt(albumId), albumAt);
    await play('Album');
    await pause();
    _saw('folder found: it plays from its new place, position kept');

    // ---- 6. delete the loaded book
    await play('The Hobbit');
    await closePlayer();
    await choose(rowDeleteKey, 'The Hobbit');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The audio file stays on your device'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(deleteConfirmKey));
    await until(
      tester,
      'the book is gone',
      () async => (await world.books()).length == 1,
    );
    await until(
      tester,
      'its bookmark is released',
      () async => (await kept()).length == 1,
    );
    expect(await held(), 0);
    expect(listEquals(copy.readAsBytesSync(), original), isTrue);
    _saw('deleted: the file is untouched, bookmark and access are gone');

    // ---- 7. the app ends while a book plays
    await tester.pumpAndSettle();
    await play('Album');
    expect(await held(), 1);
    await world.close();
    await until(tester, 'the access ends', () async => await held() == 0);
    _saw('ended: nothing holds access after the app let go of the player');
  }, skip: hostPlayer == null && !onTestCopy);
}

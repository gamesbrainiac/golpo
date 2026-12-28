// Device journey: what goes wrong while a book downloads
// (add-search-and-downloads task 4.3,
// features/search-to-listen/faults_journey.feature).
//
// Six times the same start, through the app's own screens: a book is found,
// the listener signs in to its store and spends one credit, the first of its
// three files is complete and the second is half way. Then one thing breaks:
//  - the process is killed, and killed again right after the library took the
//    finished book;
//  - the connection breaks and the links have expired;
//  - Wi-Fi is gone and there is only a cellular connection;
//  - the disk is full;
//  - the links have expired and so has the sign-in;
//  - the sign-in expires while the app is not running.
// Every time the download must go on from the bytes it has, and end with ONE
// book, three files each fetched once, and one credit spent.
//
// Real and not real: as in search_download_play_test.dart. The faults are put
// in at the edges only: the HTTPS server inside this process, what the device
// says about its connection and its free space, and the file the bytes are
// written to. A process cannot kill itself and go on testing, so a kill is a
// copy of the database and the files as they were at that moment, over which
// the app starts anew (DownloadJourney.kill). The Dart engine moves the bytes;
// what Android's own background engine does after a kill is not shown here.
//
// Each fault prints two lines, "JOURNEY <fault>: <what was seen>" and "JOURNEY
// <fault> end: <how it ended>"; the feature file's steps read them.
//
// On the host it runs through `app/test/e2e/`.
@Timeout(Duration(seconds: 150))
library;

import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show FilledButton;

import 'e2e/environment.dart';
import 'support/credit_store_world.dart';
import 'support/download_journey.dart';
import 'support/plugin_world.dart';

void _saw(String what) => debugPrint('JOURNEY $what');

/// The device's disk: endless until [fillAfter].
final class _Disk implements DownloadFreeSpaceProbe, PartFileSystem {
  static const _plenty = 1 << 30;
  static const _files = IoPartFileSystem();

  int? _room;
  var _free = _plenty;

  /// Something else takes the space: after [bytes] more the disk is full.
  void fillAfter(int bytes) => _room = bytes;

  /// The listener deleted something. Nothing tells the app.
  void freeUp() {
    _room = null;
    _free = _plenty;
  }

  @override
  Future<int> freeBytes() async => _free;

  @override
  Stream<void> get changes => const Stream.empty();

  @override
  Future<PartFileHandle> open(String path) async =>
      _DiskFile(this, await _files.open(path));

  @override
  Future<void> delete(String path) => _files.delete(path);
}

final class _DiskFile implements PartFileHandle {
  _DiskFile(this._disk, this._file);

  final _Disk _disk;
  final PartFileHandle _file;

  /// Writes what fits, as a real disk does, before it says ENOSPC.
  @override
  Future<void> append(List<int> bytes) async {
    final room = _disk._room;
    if (room == null || bytes.length <= room) {
      if (room != null) _disk._room = room - bytes.length;
      return _file.append(bytes);
    }
    _disk
      .._room = 0
      .._free = 0;
    await _file.append(bytes.sublist(0, room));
    throw const FileSystemException(
      'write failed',
      '',
      OSError('No space left on device', 28),
    );
  }

  @override
  Future<int> length() => _file.length();

  @override
  Future<void> truncate(int length) => _file.truncate(length);

  @override
  Future<void> close() => _file.close();
}

/// A book that was bought and is on its way.
final class _Purchase {
  _Purchase._(this.tester, this.app, this.world, this._plugins);

  static const _lengths = [
    Duration(minutes: 1),
    Duration(minutes: 1),
    Duration(minutes: 1),
  ];

  /// Buys the book. With [hold] the second file stops half way, its
  /// connection open; [prepare] runs before the app starts.
  static Future<_Purchase> make(
    WidgetTester tester, {
    bool hold = true,
    void Function(DownloadJourney app, CreditStoreWorld world)? prepare,
  }) async {
    final app = await DownloadJourney.start(tester, fileLength: _lengths.first);
    final (plugins, world) = (await tester.runAsync(
      () async => (
        await creditStorePlugins(),
        await CreditStoreWorld.mount(app.https, lengths: _lengths),
      ),
    ))!;
    addTearDown(world.files.releaseAll);
    final it = _Purchase._(tester, app, world, plugins);
    if (hold) it.second.holdAfter = it.half;
    prepare?.call(app, world);
    await it.launch();
    await it._buy();
    if (hold) {
      await until(
        tester,
        'half of the second file is on the disk',
        () async => await it.onDisk() == it.half,
      );
      final record = await it.record();
      expect(record.entry.state, DownloadEntryState.active);
      expect(record.files.map((f) => f.state), [
        DownloadFileState.complete,
        DownloadFileState.transferring,
        DownloadFileState.pending,
      ]);
      await it.nothingInLibrary();
    }
    return it;
  }

  final WidgetTester tester;
  final DownloadJourney app;
  final CreditStoreWorld world;
  final JourneyPlugins _plugins;
  final signIn = SignsInAtOnce();
  late final DownloadEntry entry;

  late final second = world.file(1);
  late final int half = second.bytes.length ~/ 2;

  Future<void> launch() => app.launch(own: _plugins, signIn: signIn);

  Future<void> shown(String what, Finder finder) =>
      until(tester, what, () => finder.evaluate().isNotEmpty);

  Finder _primary(String label) => find.descendant(
    of: find.byKey(pluginBookPrimaryKey),
    matching: find.byWidgetPredicate(
      (w) =>
          w is FilledButton &&
          w.onPressed != null &&
          w.child is Text &&
          (w.child! as Text).data == label,
      description: 'the button "$label"',
    ),
  );

  /// Search, sign in, confirm one credit, look at the Downloads tab.
  Future<void> _buy() async {
    await tapTab(tester, 'Search');
    await shown('the Search tab', find.byKey(searchFieldKey));
    await tester.enterText(find.byKey(searchFieldKey), creditTitle);
    final result = find.byKey(searchResultKey(creditStoreId, creditItemId));
    await shown('the search result', result);
    FocusManager.instance.primaryFocus?.unfocus();
    await tapWhenStill(tester, 'the result', result);
    await tapWhenStill(tester, 'the button "Sign in"', _primary('Sign in'));
    await tapWhenStill(
      tester,
      'the button "Use 1 credit"',
      _primary('Use 1 credit'),
    );
    final confirm = find.byKey(spendConfirmKey);
    await until(
      tester,
      'Confirm can be tapped',
      () =>
          confirm.evaluate().isNotEmpty &&
          tester.widget<FilledButton>(confirm).onPressed != null,
    );
    await tapWhenStill(tester, 'Confirm', confirm);
    await until(
      tester,
      'the title is in the download queue',
      () async => (await app.downloads()).isNotEmpty,
    );
    entry = (await app.downloads()).single;
    await openDownloads();
    spentOnce();
  }

  Finder get row => find.byKey(downloadRowKey(entry.id));

  Finder inRow(String text) =>
      find.descendant(of: row, matching: find.textContaining(text));

  Finder control(String action) =>
      find.byKey(downloadControlKey(entry.id, action));

  Future<void> openDownloads() async {
    await tapTab(tester, 'Downloads');
    await shown('the row of the download', row);
  }

  /// The entry and its files as stored.
  Future<DownloadRecord> record() async => (await tester.runAsync(
    () async =>
        (await app.container.read(downloadsObservedStoreProvider.future))
            .find(entry.id),
  ))!;

  /// The bytes of the second file on the disk.
  Future<int> onDisk() async {
    final paths = (await tester.runAsync(
      () => app.container.read(downloadPathsProvider.future),
    ))!;
    final file = File(paths.partFile(entry.id, 1));
    return file.existsSync() ? file.lengthSync() : 0;
  }

  Future<void> nothingInLibrary() async =>
      expect(await app.books(), isEmpty, reason: 'no book before the end');

  void spentOnce() {
    expect(world.store.acquireRequests, hasLength(1), reason: 'one acquire');
    expect(world.store.charges, hasLength(1), reason: 'one charge');
    expect(world.store.credits, 2, reason: 'one credit spent');
  }

  /// Waits until the entry is stored as [state] with [reason], and says so.
  Future<void> waits(DownloadEntryState state, String reason) async {
    await until(tester, 'the download is ${state.name}: $reason', () async {
      final now = (await record()).entry;
      return now.state == state && now.stateReason == reason;
    });
  }

  /// Waits for the end and checks it: one book, one entry, one credit, every
  /// file fetched once and the second one in two parts, the later from byte
  /// [resumedAt]. (Its hash was checked against the store's before it was
  /// handed over, so the two parts fit.) Answers what to print.
  Future<String> ends({required int resumedAt}) async {
    await shown(
      'the download is "Added to library"',
      inRow('Added to library'),
    );
    final book = (await app.books()).single;
    expect(book.id, entry.bookId);
    expect(book.title, creditTitle);
    expect(book.sourceId, creditStoreId);
    final DownloadRecord(entry: ended, :files) = await record();
    expect((await app.downloads()).single.id, ended.id);
    expect(ended.state, DownloadEntryState.finished);
    expect(files.map((f) => f.state).toSet(), {DownloadFileState.complete});
    String name(int i) => CreditStoreWorld.fileName(i);
    expect(world.files.requests, [
      (path: name(0), range: null, status: HttpStatus.ok),
      (path: name(1), range: null, status: HttpStatus.ok),
      (
        path: name(1),
        range: 'bytes=$resumedAt-',
        status: HttpStatus.partialContent,
      ),
      (path: name(2), range: null, status: HttpStatus.ok),
    ]);
    spentOnce();
    // One copy of the sound, too.
    final sounds = [
      for (final f in app.root.listSync(recursive: true))
        if (f is File && f.lengthSync() == second.bytes.length) f.path,
    ];
    expect(sounds, hasLength(_lengths.length), reason: 'no second copy');
    await tapTab(tester, 'Library');
    final rows = find.descendant(
      of: find.byType(BookRow),
      matching: find.text(creditTitle),
    );
    await shown('the library row', rows);
    expect(rows, findsOneWidget);
    return 'one book, 2 credits left';
  }
}

void main() {
  testWidgets('the process is killed', (tester) async {
    final it = await _Purchase.make(tester);
    final app = it.app;
    await app.kill();
    final committed = Completer<void>();
    app.interceptHandoff = (library) => (download) async {
      final result = await library(download);
      committed.complete();
      // The library has the book; the queue never hears of it.
      await Completer<void>().future;
      return result;
    };
    await it.launch();
    await it.openDownloads();
    await until(
      tester,
      'the library took the finished book',
      () => committed.isCompleted,
    );
    expect(await app.books(), hasLength(1));
    expect((await it.record()).entry.state, DownloadEntryState.active);
    await app.kill();
    app.interceptHandoff = null;
    await it.launch();
    expect(
      (await it.record()).entry.state,
      isNot(DownloadEntryState.needsAttention),
    );
    await it.openDownloads();
    _saw('killed: half way through file 2, then at the hand-over');
    final end = await it.ends(resumedAt: it.half);
    expect(it.signIn.shown, 1, reason: 'the sign-in outlives the process');
    await picture('killed');
    _saw('killed end: $end');
    await app.close();
  });

  testWidgets('the links expire', (tester) async {
    final it = await _Purchase.make(tester);
    final links = it.world.descriptors;
    it.world.expireLinks();
    it.second.drop();
    await until(tester, 'an old link is refused', () => it.world.refused > 0);
    final end = await it.ends(resumedAt: it.half);
    expect(it.world.refused, 1);
    expect(it.world.descriptors, links + 1, reason: 'the links were renewed');
    expect(it.signIn.shown, 1);
    _saw('expired link: refused once, asked for new links once');
    _saw('expired link end: $end');
    await it.app.close();
  });

  testWidgets('Wi-Fi is lost', (tester) async {
    final it = await _Purchase.make(tester);
    it.app.network.set(const [ConnectivityResult.mobile]);
    it.second.drop();
    await it.waits(DownloadEntryState.waiting, WaitingReason.wifi.code);
    await it.shown('the row says why', it.inRow('Waiting for Wi-Fi'));
    await picture('no-wifi');
    // Longer than the engine's first retry would take.
    final asked = it.world.files.requests.length;
    final watch = Stopwatch()..start();
    await until(
      tester,
      'three seconds pass',
      () => watch.elapsed > const Duration(seconds: 3),
    );
    expect(
      it.world.files.requests,
      hasLength(asked),
      reason: 'nothing is fetched over the cellular connection',
    );
    expect(await it.onDisk(), it.half);
    await it.nothingInLibrary();
    _saw('no Wi-Fi: waiting, nothing fetched over cellular');
    it.app.network.set(const [ConnectivityResult.wifi]);
    final end = await it.ends(resumedAt: it.half);
    _saw('no Wi-Fi end: $end');
    await it.app.close();
  });

  testWidgets('the disk is full', (tester) async {
    final disk = _Disk();
    late final int room;
    final it = await _Purchase.make(
      tester,
      hold: false,
      prepare: (app, world) {
        app
          ..freeSpace = disk
          ..partFiles = disk;
        room = world.file(1).bytes.length ~/ 3;
        disk.fillAfter(world.file(0).bytes.length + room);
      },
    );
    await it.waits(DownloadEntryState.waiting, WaitingReason.storage.code);
    await it.shown('the row says why', it.inRow('Not enough storage'));
    await picture('disk-full');
    expect(await it.onDisk(), room, reason: 'what fitted is kept');
    // The listener looks at the library, makes room and comes back.
    await tapTab(tester, 'Library');
    await it.nothingInLibrary();
    it.spentOnce();
    _saw('full disk: waiting for storage, nothing in the library');
    disk.freeUp();
    await it.openDownloads();
    final end = await it.ends(resumedAt: room);
    _saw('full disk end: $end');
    await it.app.close();
  });

  testWidgets('the sign-in expires', (tester) async {
    final it = await _Purchase.make(tester);
    it.world
      ..expireLinks()
      ..store.revokeSessions();
    it.second.drop();
    await until(
      tester,
      'the download needs attention',
      () async =>
          (await it.record()).entry.state == DownloadEntryState.needsAttention,
    );
    expect((await it.record()).entry.attentionFix, DownloadManager.signInFix);
    final fix = it.control('sign-in');
    await it.shown('the button "Sign in" on the download', fix);
    await picture('signed-out');
    expect(await it.onDisk(), it.half);
    await it.nothingInLibrary();
    it.spentOnce();
    expect(it.signIn.shown, 1, reason: 'nobody is asked to sign in unasked');
    _saw('signed out: the download offers "Sign in"');
    await tapWhenStill(tester, 'Sign in', fix);
    final end = await it.ends(resumedAt: it.half);
    expect(it.signIn.shown, 2);
    _saw('signed out end: $end');
    await it.app.close();
  });

  testWidgets('the sign-in expires while the app is dead', (tester) async {
    final it = await _Purchase.make(tester);
    await it.app.kill();
    it.world.store.revokeSessions();
    await it.launch();
    await it.openDownloads();
    await it.waits(
      DownloadEntryState.needsAttention,
      RefreshAttention.signIn.code,
    );
    final fix = it.control('sign-in');
    await it.shown('the button "Sign in" on the download', fix);
    expect(await it.onDisk(), it.half);
    await it.nothingInLibrary();
    _saw('signed out while dead: the download offers "Sign in"');
    await tapWhenStill(tester, 'Sign in', fix);
    final end = await it.ends(resumedAt: it.half);
    expect(it.signIn.shown, 2);
    _saw('signed out while dead end: $end');
    await it.app.close();
  });
}

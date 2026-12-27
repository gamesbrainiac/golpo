// The download pipeline wired into the app (task 3.37 of
// add-search-and-downloads): from the acquisition flow's download step to a
// book in the library, through the app's own providers, the real core
// objects, a real library database file, real folders and an in-process
// range server. No network, no wall-clock waits: the core's clock fires its
// timers at once.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/player/playback_error_text.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

import '../../support/downloads_wiring_rig.dart';
import '../../support/player_harness.dart';

/// Allows every connection and records the allowlist it was asked under;
/// [onFirst] runs before the first answer.
final class _RecordingPolicy implements TransferConnectionPolicy {
  _RecordingPolicy(this.onFirst);

  final Future<void> Function() onFirst;
  final asked = <List<String>>[];

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async {
    asked.add(request.allowlist.patterns);
    if (asked.length == 1) await onFirst();
    return const ConnectionAllowed();
  }
}

void main() {
  late WiringRig rig;

  setUp(() async {
    rig = await WiringRig.start();
    addTearDown(() => rig.close());
  });

  Future<LibraryBook> bookFrom(String itemId) async {
    final url = pluginBookSourceUrl(wiringPluginId, itemId);
    final books = await rig.libraryBooks();
    return books.singleWhere((b) => b.sourceUrl == url);
  }

  test('a confirmed acquisition downloads, verifies and lands in the '
      'library', () async {
    await rig.launch();
    rig.offer(
      'dracula',
      'dracula.mp3',
      wiringAudio,
      sha256: await rig.sha256Of(wiringAudio),
    );
    // Hold the transfer half way, so the tab sees it progress.
    rig.server.files['dracula.mp3']!.holdAfter = 3000;

    final started = await rig.acquire('dracula', 'Dracula');
    expect(started, isA<DownloadStarted>());

    final midway = await rig.itemsWhere(
      (items) => items.any(
        (i) =>
            i.entry.state == DownloadEntryState.active &&
            i.bytesDone >= 3000 &&
            i.bytesDone < i.totalBytes,
      ),
    );
    expect(midway.single.entry.title, 'Dracula');
    expect(midway.single.sourceName, 'Mock Store');
    expect(midway.single.percent, inInclusiveRange(1, 99));
    rig.server.files['dracula.mp3']!.release();

    final done = await rig.entryIn('Dracula', DownloadEntryState.finished);
    expect(done.bytesDone, wiringAudio.length);
    // No link was ever made, and nothing is left of the entry's folder: the
    // library moved the staged file, the manager removed the rest at once
    // (not at the next launch's sweep).
    expect(rig.linksUnderRoot(), isEmpty);
    expect(Directory('${rig.root}/Downloads/${done.id}').existsSync(), isFalse);
    expect(rig.stagedFilesLeft(), isEmpty);

    final book = await bookFrom('dracula');
    expect(book.id, done.entry.bookId, reason: 'the book id from enqueue');
    expect(book.sourceId, wiringPluginId);
    final storage = await rig.controller.storage.first;
    expect(storage.downloadedBytes, wiringAudio.length);
    expect(storage.inProgressBytes, 0);

    await rig.controller.openInLibrary(book.id);
    expect(rig.opened, [book.id]);

    await rig.controller.clearFinished(done.id);
    await rig.itemsWhere((items) => items.isEmpty);
    expect(await bookFrom('dracula'), isNotNull, reason: 'the book stays');
  });

  test('after a plugin update, the next file of a running download goes out '
      'under the new allowlist', () async {
    final policy = _RecordingPolicy(() async {
      rig.plugins.updateTo(const ['other.example']);
      await pumpEventQueue();
    });
    rig.transferPolicy = policy;
    await rig.launch();
    rig.offerMany('two', {'1.mp3': wiringAudio, '2.mp3': wiringAudio});
    expect(await rig.acquire('two', 'Two Files'), isA<DownloadStarted>());
    await rig.entryIn('Two Files', DownloadEntryState.finished);
    expect(policy.asked, [
      ['files.example'],
      ['other.example'],
    ]);
  });

  test('each file of a download leaves an entry in the log of its plugin '
      '(NRL-102)', () async {
    final lab = await SecretLeakLab.create(
      source: 'export default {};',
      capabilities: const {PluginCapability.source},
      network: const ['files.example'],
    );
    addTearDown(lab.dispose);
    rig.plugins.requestLog = lab.requests;
    await rig.launch();
    rig.offerMany('two', {'1.mp3': wiringAudio, '2.mp3': wiringAudio});
    expect(await rig.acquire('two', 'Two Files'), isA<DownloadStarted>());
    await rig.entryIn('Two Files', DownloadEntryState.finished);
    final stored = await lab.logs.query(wiringPluginId, requests: true);
    final infos = [for (final e in stored) PluginRequestInfo.of(e)!];
    expect({for (final i in infos) i.file}, {1, 2});
    expect(infos, hasLength(2));
    for (final info in infos) {
      expect(info.purpose, RequestPurpose.download);
      expect(info.received, wiringAudio.length);
      expect(info.failed, isFalse);
      expect(info.url, endsWith('….mp3'));
    }
  });

  test('an AES-CTR title is decrypted before the library gets it', () async {
    await rig.launch();
    final key = ContentKey(
      scheme: ContentKeyScheme.aes128Ctr,
      key: List.generate(16, (i) => 0x10 + i),
      iv: List.generate(16, (i) => 0x40 + i),
    );
    final cipher = await rig.encryptCtr(wiringAudio, key);
    expect(cipher, isNot(wiringAudio));
    rig.offer(
      'carmilla',
      'carmilla.bin',
      cipher,
      sha256: await rig.sha256Of(cipher),
      contentKey: key,
    );

    expect(await rig.acquire('carmilla', 'Carmilla'), isA<DownloadStarted>());
    final done = await rig.entryIn('Carmilla', DownloadEntryState.finished);

    final book = await bookFrom('carmilla');
    expect(book.id, done.entry.bookId);
    // The key is gone once the book is handed off.
    expect(await rig.plugins.contentKeys.read(done.entry.bookId), isNull);
  });

  test('a checksum mismatch needs attention and offers Retry', () async {
    await rig.launch();
    rig.offer('bad', 'bad.mp3', wiringAudio, sha256: 'ab' * 32);

    expect(await rig.acquire('bad', 'Bad Copy'), isA<DownloadStarted>());
    final item = await rig.entryIn(
      'Bad Copy',
      DownloadEntryState.needsAttention,
    );
    expect(attentionFixesFor(item), [AttentionFix.retry, AttentionFix.remove]);
    expect(DownloadsText.attentionFor(item.entry.stateReason), isNotNull);
    expect(await rig.libraryBooks(), isEmpty);
  });

  test(
    'a sign-in the source asks for is offered, and Sign in resumes',
    () async {
      await rig.launch();
      rig.offer('vault', 'vault.mp3', wiringAudio);
      // The link is refused once; the refresh then says sign in.
      rig.server.files['vault.mp3']!
        ..refuseWith = HttpStatus.unauthorized
        ..refusals = 1;
      rig.plugins.refreshAnswers['vault'] = const DescriptorFetchFailed(
        DescriptorFetchError.authRequired,
      );

      expect(await rig.acquire('vault', 'Vault'), isA<DownloadStarted>());
      final item = await rig.entryIn(
        'Vault',
        DownloadEntryState.needsAttention,
      );
      expect(item.entry.attentionFix, DownloadManager.signInFix);
      expect(attentionFixesFor(item).first, AttentionFix.signIn);

      rig.plugins.refreshAnswers.remove('vault');
      expect(await rig.controller.resumeAfterSignIn(wiringPluginId), 1);
      await rig.entryIn('Vault', DownloadEntryState.finished);
      expect(await bookFrom('vault'), isNotNull);
    },
  );

  group('a sign-in anywhere resumes waiting downloads of that plugin', () {
    PluginAccountChange change(String pluginId, PluginAccountState state) =>
        PluginAccountChange(
          pluginId,
          PluginAccountSnapshot(state: state, updatedAt: DateTime.utc(2026)),
        );

    Future<void> waitForSignIn(String itemId, String title) async {
      rig.offer(itemId, '$itemId.mp3', wiringAudio);
      rig.server.files['$itemId.mp3']!
        ..refuseWith = HttpStatus.unauthorized
        ..refusals = 1;
      rig.plugins.refreshAnswers[itemId] = const DescriptorFetchFailed(
        DescriptorFetchError.authRequired,
      );
      expect(await rig.acquire(itemId, title), isA<DownloadStarted>());
      await rig.entryIn(title, DownloadEntryState.needsAttention);
      rig.plugins.refreshAnswers.remove(itemId);
    }

    test(
      'the account becoming signed in, with no call from any screen',
      () async {
        await rig.launch();
        await waitForSignIn('vault', 'Vault');
        // Another plugin's sign-in, and a sign-out, change nothing.
        rig.accountChanges
          ..add(change('other-plugin', PluginAccountState.signedIn))
          ..add(change(wiringPluginId, PluginAccountState.signedOut))
          ..add(change(wiringPluginId, PluginAccountState.authRequired));
        await pumpEventQueue();
        expect(
          (await rig.entryIn(
            'Vault',
            DownloadEntryState.needsAttention,
          )).entry.attentionFix,
          DownloadManager.signInFix,
        );

        rig.accountChanges.add(
          change(wiringPluginId, PluginAccountState.signedIn),
        );
        await rig.entryIn('Vault', DownloadEntryState.finished);
        expect(await bookFrom('vault'), isNotNull);
      },
    );

    test('a sign-in whose account read failed counts as signed in', () async {
      await rig.launch();
      await waitForSignIn('late', 'Late');
      rig.accountChanges.add(
        change(wiringPluginId, PluginAccountState.unknown),
      );
      await rig.entryIn('Late', DownloadEntryState.finished);
    });

    test('a sign-out cancels nothing', () async {
      await rig.launch();
      rig.offer('held', 'held.mp3', wiringAudio);
      rig.server.files['held.mp3']!.holdAfter = 3000;
      expect(await rig.acquire('held', 'Held'), isA<DownloadStarted>());
      await rig.itemsWhere((items) => items.any((i) => i.bytesDone >= 3000));
      rig.accountChanges.add(
        change(wiringPluginId, PluginAccountState.signedOut),
      );
      await pumpEventQueue();
      rig.server.files['held.mp3']!.release();
      await rig.entryIn('Held', DownloadEntryState.finished);
    });
  });

  test('a download killed half way resumes from its part file at the next '
      'launch', () async {
    await rig.launch();
    rig.offer('long', 'long.mp3', wiringAudio);
    rig.server.files['long.mp3']!.holdAfter = 3000;

    expect(await rig.acquire('long', 'Long Book'), isA<DownloadStarted>());
    final midway = await rig.itemsWhere(
      (items) => items.any((i) => i.bytesDone >= 3000),
    );
    final id = midway.single.id;

    await rig.relaunch();
    final part = File('${rig.root}/Downloads/$id/0.part');
    // The new scope resumed with a range request for the rest.
    await rig.entryIn('Long Book', DownloadEntryState.finished);
    final ranged = rig.server.requests.where((r) => r.range != null).toList();
    expect(ranged.last.range, 'bytes=3000-');
    expect(ranged.last.status, HttpStatus.partialContent);
    expect(part.existsSync(), isFalse, reason: 'moved on to the library');
    final book = await bookFrom('long');
    expect(book.id, midway.single.entry.bookId);
  });

  test('a cancel during the hand-off says the download had already '
      'finished, and the book stays', () async {
    final handingOff = Completer<void>();
    final gate = Completer<void>();
    rig.interceptHandoff = (library) => (download) async {
      if (!handingOff.isCompleted) handingOff.complete();
      await gate.future;
      return library(download);
    };
    await rig.launch();
    rig.offer('late', 'late.mp3', wiringAudio);

    expect(await rig.acquire('late', 'Late Cancel'), isA<DownloadStarted>());
    await handingOff.future;
    final controller = rig.controller as ManagerDownloadsController;
    final notice = controller.notices.first;
    final items = await controller.snapshot();
    await controller.cancel(items.single.id);
    expect(await notice, DownloadsText.alreadyFinished);

    gate.complete();
    await rig.entryIn('Late Cancel', DownloadEntryState.finished);
    expect(await bookFrom('late'), isNotNull);
  });

  test('switching Wi-Fi only off moves a title waiting for Wi-Fi', () async {
    rig.connectivity.kind = NetworkKind.cellular;
    await rig.launch();
    rig.offer('mobile', 'mobile.mp3', wiringAudio);

    expect(await rig.acquire('mobile', 'On The Go'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('On The Go', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.wifi.code);

    // The same settings object the Settings screen writes through.
    final settings = await rig.container.read(
      downloadNetworkSettingsProvider.future,
    );
    expect(identical(settings, rig.composition.networkSettings), isTrue);
    await settings.setWifiOnly(false);
    await rig.entryIn('On The Go', DownloadEntryState.finished);
  });

  test('an entry larger than the free space waits, then starts when space '
      'appears', () async {
    rig.freeSpace = FakeFreeSpaceProbe(100);
    await rig.launch();
    rig.offer('big', 'big.mp3', wiringAudio);

    expect(await rig.acquire('big', 'Too Big'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('Too Big', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.storage.code);
    expect(DownloadsText.waiting(waiting.entry), 'Not enough storage');
    expect(waiting.shortfall, isNotNull);
    expect(waiting.shortfall!.message, startsWith('Needs '));
    expect(waiting.shortfall!.message, endsWith('100 B free'));
    final footer = await rig.controller.storage.first;
    expect(footer.freeBytes, 100);
    expect(DownloadsText.storageSummary(footer), endsWith('100 B free'));

    rig.freeSpace!.setFree(50 * 1000 * 1000 * 1000);
    await rig.entryIn('Too Big', DownloadEntryState.finished);
    final after = await rig.controller.storage.first;
    expect(DownloadsText.storageSummary(after), endsWith('50 GB free'));
  });

  test('space freed with no platform announcement is noticed by the timer '
      'and by "Try again"', () async {
    rig.freeSpace = FakeFreeSpaceProbe(100);
    await rig.launch();
    rig.offer('big', 'big.mp3', wiringAudio);
    expect(await rig.acquire('big', 'Too Big'), isA<DownloadStarted>());
    await rig.entryIn('Too Big', DownloadEntryState.waiting);
    final controller = rig.controller as ManagerDownloadsController;
    // The timer runs while the entry waits.
    while (!controller.storageTimerRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(rig.clock.repeating, hasLength(1));

    // Still no room: a tick changes nothing.
    rig.clock.tickRepeating();
    await controller.recheckStorage();
    await rig.entryIn('Too Big', DownloadEntryState.waiting);

    // Space is freed and nothing is announced: the next tick resumes it.
    rig.freeSpace!.free = 50 * 1000 * 1000 * 1000;
    rig.clock.tickRepeating();
    await rig.entryIn('Too Big', DownloadEntryState.finished);
    while (controller.storageTimerRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(rig.clock.repeating, isEmpty);
  });

  test('unknown free space never blocks and the footer says so', () async {
    rig.freeSpace = FakeFreeSpaceProbe();
    await rig.launch();
    rig.offer('any', 'any.mp3', wiringAudio);

    expect(await rig.acquire('any', 'Any Size'), isA<DownloadStarted>());
    await rig.entryIn('Any Size', DownloadEntryState.finished);
    final footer = await rig.controller.storage.first;
    expect(footer.freeBytes, isNull);
    expect(
      DownloadsText.storageSummary(footer),
      endsWith('free space unknown'),
    );
  });

  test('with only Wi-Fi allowed, a title waits on mobile data and starts '
      'when Wi-Fi appears, with no user action', () async {
    rig.connectivity.kind = NetworkKind.cellular;
    await rig.launch();
    rig.offer('roam', 'roam.mp3', wiringAudio);

    expect(await rig.acquire('roam', 'Roaming'), isA<DownloadStarted>());
    final waiting = await rig.entryIn('Roaming', DownloadEntryState.waiting);
    expect(waiting.entry.stateReason, WaitingReason.wifi.code);

    rig.connectivity.kind = NetworkKind.wifi;
    await rig.entryIn('Roaming', DownloadEntryState.finished);
  });

  test(
    'offline holds new starts, and going back online resumes them',
    () async {
      rig.connectivity.kind = NetworkKind.offline;
      await rig.launch();
      rig.offer('dark', 'dark.mp3', wiringAudio);

      expect(await rig.acquire('dark', 'Underground'), isA<DownloadStarted>());
      final waiting = await rig.entryIn(
        'Underground',
        DownloadEntryState.waiting,
      );
      expect(waiting.entry.stateReason, WaitingReason.network.code);

      rig.connectivity.kind = NetworkKind.wifi;
      await rig.entryIn('Underground', DownloadEntryState.finished);
    },
  );

  group('a book plays while it downloads', () {
    final second = Uint8List.fromList(
      File('../packages/golpo_core/test/fixtures/audio/untagged.mp3')
          .readAsBytesSync(),
    );

    /// Starts a two-file book, holds the second file, and plays the first
    /// through the app's launcher on the fake backend.
    Future<(DownloadItem, PlaybackEngine)> playFirstFile() async {
      await rig.launch(extraOverrides: playerOverrides());
      rig.offerMany('two', {'one.mp3': wiringAudio, 'two.mp3': second});
      rig.server.files['two.mp3']!.holdAfter = second.length ~/ 2;
      expect(await rig.acquire('two', 'Two Files'), isA<DownloadStarted>());
      final ready = await rig.itemsWhere(
        (items) => items.any((i) => i.canPlayWhileDownloading),
      );
      final item = ready.single;
      expect(item.entry.state, DownloadEntryState.active);
      final launched = await rig.container
          .read(bookLauncherProvider)
          .open(item.entry.bookId);
      expect(launched, BookLaunchResult.opened);
      final engine = await rig.container.read(playbackEngineProvider.future);
      return (item, engine);
    }

    test('the first complete file plays from staging, and when the download '
        'completes the player moves to the library copy at the same '
        'position, with no restart', () async {
      final (item, engine) = await playFirstFile();
      final backend = testPlayer.backend;
      final staged = '${rig.root}/Downloads/${item.id}/staged/0.mp3';
      expect(backend.callsNamed('load').single.args.first, [
        BackendSource(staged),
      ]);
      expect(File(staged).existsSync(), isTrue);

      testPlayer.clock.advance(const Duration(seconds: 20));
      await pumpEventQueue();
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.position, const Duration(seconds: 20));

      rig.server.files['two.mp3']!.release();
      await rig.entryIn('Two Files', DownloadEntryState.finished);
      await pumpEventQueue();

      final book = await bookFrom('two');
      expect(book.id, item.entry.bookId);
      expect(rig.stagedFilesLeft(), isEmpty);
      expect(engine.state.bookId, book.id);
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.error, isNull);
      expect(
        engine.state.position,
        greaterThanOrEqualTo(const Duration(seconds: 20)),
      );
      expect(
        engine.state.position,
        lessThan(const Duration(seconds: 25)),
        reason: 'no jump',
      );
      expect(backend.callsNamed('load'), hasLength(1), reason: 'no restart');
      final moved =
          backend.callsNamed('updateSources').last.args.first
              as List<BackendSource>;
      expect(moved, hasLength(2));
      expect(
        moved.every((s) => s.location.startsWith('${rig.root}/Books/')),
        isTrue,
        reason: 'the library copy',
      );
      expect(backend.status.isSounding, isTrue);
    });

    test('cancelled while playing: the staged files are deleted, the first '
        'file plays to its end, then the player stops with "Download '
        'cancelled"', () async {
      final (item, engine) = await playFirstFile();
      final staged = Directory('${rig.root}/Downloads/${item.id}');
      expect(staged.existsSync(), isTrue);

      await rig.controller.cancel(item.id);
      await rig.itemsWhere((items) => items.isEmpty);
      await pumpEventQueue();
      expect(staged.existsSync(), isFalse, reason: 'the partial data is gone');
      expect(await rig.libraryBooks(), isEmpty);
      // Nothing stops the file the listener is in.
      expect(engine.state.status, PlaybackStatus.playing);
      expect(engine.state.error, isNull);

      testPlayer.clock.advance(const Duration(hours: 1));
      await pumpEventQueue();
      expect(engine.state.status, PlaybackStatus.error);
      expect(engine.state.error?.downloadStop, DownloadStop.cancelled);
      expect(
        playbackErrorText(engine.state.error!),
        DownloadPlaybackStrings.cancelled,
      );
      expect(testPlayer.backend.status.isSounding, isFalse);
    });
  });

  test('the Downloads tab runs on the real manager, empty at first', () async {
    await rig.launch();
    expect(rig.controller, isA<ManagerDownloadsController>());
    expect(await rig.controller.items.first, isEmpty);
  });

  test('a pending acquisition survives a restart, shows as Waiting for '
      'confirmation, and once verified becomes ONE download row', () async {
    final entitlement = FakeEntitlementPort.answering(
      const EntitlementDenied(),
    );
    final acquire = FakeAcquirePort.answering(const AcquireNotSent('never'));
    rig.bookPorts = _ScriptedBookPorts(entitlement, acquire);
    await rig.launch();
    final audio = await rig.sha256Of(wiringAudio);
    rig.offer('dracula', 'dracula.mp3', wiringAudio, sha256: audio);

    // A spend whose answer was `pending`, then the app is killed.
    final services = await rig.container.read(
      acquisitionServicesProvider.future,
    );
    await services.audit.start(
      pluginId: wiringPluginId,
      pluginName: 'Mock Store',
      sourceId: 'dracula',
      title: 'Dracula',
      creditCost: 1,
    );
    await rig.relaunch();

    // The tab lists it, from the store, before anything is confirmed.
    final seen = <List<DownloadItem>>[];
    final sub = rig.controller.items.listen(seen.add);
    addTearDown(sub.cancel);
    final waiting = await rig.itemsWhere(
      (items) => items.any((i) => i.pending != null),
    );
    final row = waiting.singleWhere((i) => i.pending != null);
    expect(row.entry.title, 'Dracula');
    expect(row.sourceName, 'Mock Store');
    // The stepping clock runs the whole 2 minute schedule at once: the store
    // has said "not yet" every time.
    expect(row.pending!.status, PendingStatus.notOwned);

    // The store confirms; the network comes back (offline, then online).
    entitlement.handler = (_) async => const EntitlementVerified();
    rig.clock.advance(const Duration(minutes: 1));
    rig.connectivity.kind = NetworkKind.offline;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    rig.connectivity.kind = NetworkKind.wifi;
    final done = await rig.entryIn('Dracula', DownloadEntryState.finished);
    expect(done.pending, isNull);
    // Never a second spend, never two rows of the title.
    expect(acquire.calls, isEmpty);
    expect(rig.plugins.calls.where((c) => c == 'dracula'), isNotEmpty);
    for (final items in seen) {
      expect(
        items.where((i) => i.entry.title == 'Dracula'),
        hasLength(lessThanOrEqualTo(1)),
        reason: 'one row per title at every moment',
      );
    }
    final rows = await rig.controller.items.first;
    expect(rows.where((i) => i.pending != null), isEmpty);
    final after = await rig.container.read(acquisitionServicesProvider.future);
    expect(
      [for (final a in await after.audit.list()) a.outcome],
      [AcquisitionOutcome.completed],
    );
  });
}

/// Scripted plugin ports for the pending checks; everything else is unused.
final class _ScriptedBookPorts implements PluginBookPorts {
  _ScriptedBookPorts(this.entitlement, this.acquire);

  @override
  final EntitlementPort entitlement;

  @override
  final AcquirePort acquire;

  @override
  AcquisitionTextRedactor get auditRedactor =>
      (_, text) => text;

  @override
  DetailsPort get details => throw UnimplementedError();

  @override
  AccountPort get account => throw UnimplementedError();

  @override
  SignInPort get signIn => throw UnimplementedError();

  @override
  PluginGenerationPort get generations => FakePluginGenerations();

  @override
  PluginBookDetails? fullDetails(PluginTitle title) => null;

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async => null;

  @override
  Future<File?> downloadSample(
    String pluginId,
    Uri url,
    Future<void> cancelled,
  ) async => null;
}

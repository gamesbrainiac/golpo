import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/bootstrap.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/theme_mode_controller.dart';
import 'package:golpo/features/settings/theme_mode_store.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart' show PlaybackEngine, SettingsStore;
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support/device_fixtures.dart';
import 'support/library_harness.dart';
import 'support/shell_harness.dart';

/// A store that records what startup does to it. Only `load` is allowed.
class _RecordingStore implements ThemeModeStore {
  _RecordingStore(this.mode);

  final ThemeMode? mode;
  final calls = <String>[];

  @override
  Future<ThemeMode?> load() async {
    calls.add('load');
    return mode;
  }

  @override
  Future<void> save(ThemeMode mode) async {
    calls.add('save');
  }
}

/// A store whose read never finishes, like a hung platform channel.
class _HungStore implements ThemeModeStore {
  @override
  Future<ThemeMode?> load() => Completer<ThemeMode?>().future;

  @override
  Future<void> save(ThemeMode mode) async {}
}

/// Fails the test on any attempt to create an HTTP client.
class _NoNetwork extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    throw TestFailure('startup touched the network before the first frame');
  }
}

/// Runs [bootstrap] under fake time and returns its overrides once finished,
/// or null while it is still waiting.
List<Override>? _bootstrapIn(
  FakeAsync async, {
  required ThemeModeStore store,
  required Future<AppInfo> Function() readAppInfo,
}) {
  List<Override>? result;
  unawaited(
    bootstrap(
      store: store,
      readAppInfo: readAppInfo,
    ).then((value) => result = value),
  );
  async.flushMicrotasks();
  return result;
}

void main() {
  const info = AppInfo(version: '9.9.9', buildNumber: '7');

  testWidgets('the first frame has theme and app info and nothing is pending', (
    tester,
  ) async {
    final store = _RecordingStore(ThemeMode.dark);
    final network = _NoNetwork();

    // Under fake time with microtasks only: an awaited timer or I/O before
    // the first frame leaves `overrides` null and fails here, not by hanging.
    List<Override>? overrides;
    fakeAsync((async) {
      overrides = HttpOverrides.runWithHttpOverrides(
        () => _bootstrapIn(async, store: store, readAppInfo: () async => info),
        network,
      );
    });
    expect(overrides, isNotNull, reason: 'startup awaited more than reads');
    expect(network.clients, 0);
    expect(store.calls, ['load'], reason: 'only the theme read is allowed');

    applyDevice(tester);
    // The library database is opened through these; the order of the events
    // proves it is not touched before the first frame is drawn.
    final events = <String>[];
    tester.binding.addPostFrameCallback((_) => events.add('first-frame-drawn'));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides!,
          storageRootProvider.overrideWith((ref) async {
            events.add('storage-root-read');
            return const AppStorageRoot('/unused');
          }),
          libraryDatabaseOpenerProvider.overrideWithValue((root) async {
            events.add('database-opened');
            return testLibrary.db;
          }),
          // The player waits for the first frame: the restore of the last
          // book (task 2.8) creates the engine from a post-frame callback,
          // and the backend (with the just_audio player and the audio
          // session it creates at its first load) only through the engine,
          // which never completes here.
          // The theme follow (task LIB-118) opens the database right after the
          // first frame; held back here so this test keeps showing that the
          // Library's own open comes later still. `theme_adoption_test.dart`
          // covers the follow and its order against the first frame.
          themeSettingsProvider.overrideWith(
            (ref) => Completer<SettingsStore>().future,
          ),
          audioBackendProvider.overrideWith((ref) {
            events.add('audio-backend-created');
            return FakeAudioBackend(FakeClock());
          }),
          playbackEngineProvider.overrideWith((ref) {
            events.add('playback-engine-created');
            return Completer<PlaybackEngine>().future;
          }),
        ],
        child: const GolpoApp(),
      ),
    );
    // The first frame, with no settling: it must already be the Library.
    // Nothing of the player or the database ran before it; the restore
    // started right after it, without anything waiting for it.
    expect(screenHeading('Library'), findsOneWidget);
    expect(events, ['first-frame-drawn', 'playback-engine-created']);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(container.read(appInfoProvider), info);
    expect(
      tester.binding.transientCallbackCount,
      0,
      reason: 'nothing may be animating or waiting at the first frame',
    );

    // Only afterwards the database is opened, behind the loading state.
    await tester.pumpAndSettle();
    expect(events, [
      'first-frame-drawn',
      'playback-engine-created',
      'storage-root-read',
      'database-opened',
    ]);
    expect(find.byKey(libraryEmptyStateKey), findsOneWidget);
  });

  test('bootstrap finishes on microtasks alone: no timer, no I/O', () {
    fakeAsync((async) {
      final result = _bootstrapIn(
        async,
        store: _RecordingStore(null),
        readAppInfo: () async => info,
      );
      expect(result, isNotNull, reason: 'bootstrap awaited a timer or I/O');
      expect(
        async.nonPeriodicTimerCount,
        0,
        reason: 'the read timeouts must be cancelled once the reads finish',
      );
    });
  });

  test('a hung theme read falls back to System after the timeout', () {
    fakeAsync((async) {
      List<Override>? result;
      unawaited(
        bootstrap(
          store: _HungStore(),
          readAppInfo: () async => info,
        ).then((v) => result = v),
      );
      async.elapse(startupReadTimeout - const Duration(milliseconds: 1));
      expect(result, isNull, reason: 'must still be waiting for the read');
      async.elapse(const Duration(milliseconds: 1));
      expect(result, isNotNull, reason: 'the timeout must release startup');
    });
  });

  test('both reads hung: startup waits one timeout, not two', () {
    fakeAsync((async) {
      var done = false;
      unawaited(
        bootstrap(
          store: _HungStore(),
          readAppInfo: () => Completer<AppInfo>().future,
        ).then((_) => done = true),
      );
      async.elapse(startupReadTimeout - const Duration(milliseconds: 1));
      expect(done, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(done, isTrue);
    });
  });

  testWidgets('hung reads reach the app as System theme and Unknown version', (
    tester,
  ) async {
    final overrides = await tester.runAsync(
      () => bootstrap(
        store: _HungStore(),
        readAppInfo: () => Completer<AppInfo>().future,
        timeout: const Duration(milliseconds: 10),
      ),
    );
    applyDevice(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides!, ...libraryOverrides()],
        child: const GolpoApp(),
      ),
    );
    expect(screenHeading('Library'), findsOneWidget);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    expect(container.read(appInfoProvider), AppInfo.unknown);
    expect(container.read(initialThemeModeProvider), ThemeMode.system);
  });

  test('main awaits only bootstrap before runApp', () {
    final source = File('lib/main.dart').readAsStringSync();
    final code = source
        .substring(0, source.indexOf('runApp('))
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('//'))
        .join('\n');
    final awaits = RegExp(r'\bawait\b[^;]*;').allMatches(code).toList();
    expect(awaits, hasLength(1), reason: 'only `await bootstrap(...)`');
    expect(awaits.single.group(0), contains('bootstrap('));
  });
}

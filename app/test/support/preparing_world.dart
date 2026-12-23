// Shared by the "Preparing a download" and "Fixes for a plugin without an
// account" steps and tests (task DBR-208 of add-librivox-debrid): the real
// book detail screen of a free plugin without an account, over the real
// download enqueuer, a scripted `getDownload` and the scenario's fake clock.
// Nothing here uses a real timer: waits run on the scenario clock.

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';

import 'book_detail_harness.dart';
import 'plugin_ui_harness.dart';
import 'search_a11y_harness.dart';

DownloadDescriptor preparedDescriptor() => DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https('files.example', '/a.mp3'),
      sizeBytes: 1000,
      mimeType: 'audio/mpeg',
    ),
  ],
);

/// What one scenario scripts and remembers.
class PreparingWorld {
  late final FakeDownloadSink sink = FakeDownloadSink();

  /// The scripted `getDownload`: rate-limited, 30 seconds, until changed.
  late final FakeDownloadDescriptorPort descriptors =
      FakeDownloadDescriptorPort(
        (_) async => const StartDescriptorFailed(
          'rate-limited',
          retryAfterSeconds: 30,
          pluginHasAccount: false,
        ),
      );

  /// `getDownload` calls at the moment the user last tapped.
  int callsAtTap = 0;

  /// Time to pass after the tap (the "keeps failing for 30 minutes" step).
  Duration elapseAfterTap = Duration.zero;

  bool downloadTapped = false;
}

PreparingWorld? _world;

PreparingWorld get preparingWorld {
  if (_world == null) {
    _world = PreparingWorld();
    addTearDown(() => _world = null);
  }
  return _world!;
}

/// Opens the book screen of a free [source] plugin that has no account.
/// Announcements are recorded from the start.
Future<void> openFreeBookScreen(
  WidgetTester tester, {
  String source = 'LibriVox',
}) async {
  final world = preparingWorld;
  recordAnnouncements(tester);
  final pluginId = pluginScenario.plugin(source).id;
  bookScenario
    ..details = draculaDetails(
      id: '$pluginId-0',
      availability: const FreeAvailability(),
      methods: const [AcquireMethod.free],
    )
    ..account = const AcquisitionAccount.none()
    ..downloads = AcquisitionEnqueuer(
      descriptors: world.descriptors,
      manager: world.sink,
      clock: bookScenario.clock,
    );
  await openBookFromSearch(tester, source: source);
}

/// Moves the scenario clock by [by] in steps of [step], letting the screen
/// and the waiting download step run after each one.
Future<void> passTime(
  WidgetTester tester,
  Duration by, {
  Duration step = const Duration(seconds: 1),
}) async {
  var left = by;
  while (left > Duration.zero) {
    final d = left < step ? left : step;
    bookScenario.clock.advance(d);
    await tester.pump();
    left -= d;
  }
}

/// Taps the button called [label] of the book screen.
Future<void> tapBookButton(WidgetTester tester, String label) async {
  final world = preparingWorld;
  world.callsAtTap = world.descriptors.calls;
  final button = find.descendant(
    of: find.byType(PluginBookDetailScreen),
    matching: find.text(label),
  );
  await tester.ensureVisible(button.first);
  await tester.tap(button.first);
  await tester.pump();
  await tester.pump();
  if (label == 'Download') {
    world.downloadTapped = true;
    if (world.elapseAfterTap > Duration.zero) {
      await passTime(
        tester,
        world.elapseAfterTap,
        step: const Duration(seconds: 30),
      );
      await tester.pump();
      await tester.pump();
    }
  }
}

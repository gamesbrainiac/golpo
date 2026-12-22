// The download step after an acquisition on the book detail screen (task
// SRD-214 of add-search-and-downloads; spec "Automatic download after
// acquisition").
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_detail_screen.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/book_detail_harness.dart';
import '../../support/plugin_ui_harness.dart';

DownloadDescriptor _valid() => DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https('files.example', '/a.mp3'),
      sizeBytes: 1000,
      mimeType: 'audio/mpeg',
    ),
  ],
);

Future<void> _spend(WidgetTester tester) async {
  await tester.tap(find.byKey(pluginBookPrimaryKey));
  await tester.pumpAndSettle();
  await tester.pump(spendConfirmArmDelay);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(spendConfirmKey));
  await tester.pumpAndSettle();
}

void main() {
  late FakeDownloadSink sink;
  late FakeDownloadDescriptorPort descriptors;

  Future<void> open(WidgetTester tester) async {
    sink = FakeDownloadSink();
    descriptors = FakeDownloadDescriptorPort.returning(_valid());
    bookScenario
      ..details = draculaDetails(availability: const CreditAvailability(1))
      ..account = const AcquisitionAccount.signedIn(balance: 5)
      ..downloads = AcquisitionEnqueuer(
        descriptors: descriptors,
        manager: sink,
      );
    bookScenario.ports.acquire.handler = (_) async =>
        const AcquireAccepted(pending: false);
    bookScenario.ports.entitlement.handler = (_) async =>
        const EntitlementVerified();
    await openBookFromSearch(tester);
  }

  testWidgets('a spend enqueues the download and says so', (tester) async {
    await open(tester);
    await _spend(tester);
    expect(find.text('Added to downloads'), findsOneWidget);
    expect(sink.entries, hasLength(1));
    expect(sink.entries.single.title, 'Dracula');
  });

  testWidgets('a failed start offers Download now and never respends', (
    tester,
  ) async {
    await open(tester);
    descriptors.handler = (_) async => const DescriptorFetchFailed('network');
    await _spend(tester);
    expect(find.text('You own this title. Download will retry.'), findsOne);
    expect(find.text('Download now'), findsOneWidget);
    descriptors.handler = (_) async => DescriptorFetched(_valid());
    await tester.tap(find.text('Download now'));
    await tester.pumpAndSettle();
    expect(find.text('Added to downloads'), findsOneWidget);
    expect(bookScenario.ports.acquire.calls, hasLength(1));
    expect(sink.entries, hasLength(1));
  });

  testWidgets('a rejected descriptor is attributed to the plugin', (
    tester,
  ) async {
    await open(tester);
    descriptors.handler = (_) async => const DescriptorFetchFailed(
      'plugin-fault',
      reason: 'invalid-descriptor',
    );
    await _spend(tester);
    expect(
      find.text('Mock Store: ${DownloadStartStrings.rejected}'),
      findsOneWidget,
    );
    expect(sink.requests, isEmpty);
    expect(find.text('Download now'), findsNothing);
  });
}

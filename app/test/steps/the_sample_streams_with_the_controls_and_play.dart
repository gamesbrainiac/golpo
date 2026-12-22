import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_sample_control.dart';

import '../support/book_detail_harness.dart';

/// Usage: the sample streams with the controls {'Pause sample'} and play
///
/// The private preview backend is sounding with the sample's address and the
/// button reads "Pause sample"; pausing turns it into the play control and
/// playing again resumes.
Future<void> theSampleStreamsWithTheControlsAndPlay(
  WidgetTester tester,
  String param1,
) async {
  final backend = bookScenario.samples.single;
  expect(backend.status.isSounding, isTrue);
  expect(find.text(param1), findsOneWidget);
  expect(find.byKey(pluginSampleStopKey), findsOneWidget);
  await tester.tap(find.text(param1));
  await tester.pumpAndSettle();
  expect(find.text(SampleText.play), findsOneWidget);
  expect(backend.status.playing, isFalse);
  await tester.tap(find.text(SampleText.play));
  await tester.pumpAndSettle();
  expect(backend.status.isSounding, isTrue);
}

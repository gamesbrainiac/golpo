/// [SpeechDataStatus] and its question on a page of their own, over the
/// server and the engine of [SpeechDataRig]. The place in Settings and in
/// the Text tab comes with task 3.2 of follow-the-audio.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_providers.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_status.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:material_ui/material_ui.dart';

import 'speech_data_harness.dart';

/// The page of the running test.
final class SpeechDataUi {
  SpeechDataUi._(this.rig, this._container, this.data);

  final SpeechDataRig rig;
  final ProviderContainer _container;
  final SpeechData data;

  /// Lets the server, the disk and the frames that follow go on for a while.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await tester.pump();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settle(tester);
  }

  /// Waits until [finder] finds something.
  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 50; i++) {
      if (finder.evaluate().isNotEmpty) return;
      await settle(tester);
    }
    fail('never there: $finder; state ${data.state.runtimeType}');
  }
}

/// The page of the running test, for steps.
SpeechDataUi get speechDataPage => _page!;
SpeechDataUi? _page;

/// Pumps a page with the switch "Follow the audio", which asks for the data
/// as task 3.2 will, and the state of the data below it.
Future<SpeechDataUi> speechDataUi(WidgetTester tester) async {
  final rig = (await tester.runAsync(SpeechDataRig.start))!;
  final container = ProviderContainer(
    overrides: [
      speechDataPacksProvider.overrideWithValue([rig.pack]),
      speechDataEngineProvider.overrideWithValue(rig.engine),
      platformConnectivityProvider.overrideWithValue(rig.network),
      freeSpaceProbeProvider.overrideWithValue(FakeFreeSpaceProbe()),
      storageRootProvider.overrideWith((ref) => AppStorageRoot(rig.root.path)),
      downloadNetworkSettingsProvider.overrideWith((ref) => rig.settings),
    ],
  );
  final data = (await tester.runAsync(
    () => container.read(speechDataProvider('en').future),
  ))!;
  final page = _page = SpeechDataUi._(rig, container, data);
  addTearDown(() => _page = null);
  addTearDown(() async {
    // Not waited for: what began with a tap ends with a frame, and there are
    // none any more.
    page._container.dispose();
    await tester.runAsync(rig.close);
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: GolpoTheme.dark(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final state = ref.watch(speechDataStateProvider('en')).value;
              return Column(
                children: [
                  SwitchListTile(
                    title: const Text('Follow the audio'),
                    value: state != null && state is! SpeechDataMissing,
                    onChanged: (_) =>
                        unawaited(askForSpeechDataOf(context, ref, 'en')),
                  ),
                  SpeechDataStatus(pack: rig.pack),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  await page.settle(tester);
  return page;
}

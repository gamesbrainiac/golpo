import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_state.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_transfer_policy.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo_core/downloads_io.dart';

/// The languages with speech data. Tests put small files in its place.
final speechDataPacksProvider = Provider<List<SpeechDataPack>>(
  (ref) => speechDataPacks,
);

/// Makes what moves the bytes: the app's own engine on every platform, for a
/// small download that runs while the app is open and goes on at the next
/// start. Tests put one in its place that reaches their own server only.
final speechDataEngineProvider = Provider<HttpRangeEngine Function()>(
  (ref) =>
      () => HttpRangeEngine(policy: const SpeechDataTransferPolicy()),
);

/// The speech data of a language of [speechDataPacksProvider], by its
/// [SpeechDataPack.language]. Reading it goes on with a download that the
/// listener agreed to earlier and that was not finished; nothing else starts
/// without the question.
final speechDataProvider = FutureProvider.family<SpeechData, String>((
  ref,
  language,
) async {
  final pack = ref
      .watch(speechDataPacksProvider)
      .firstWhere((pack) => pack.language == language);
  final newEngine = ref.watch(speechDataEngineProvider);
  final connectivity = ref.watch(platformConnectivityProvider);
  final freeSpace = ref.watch(freeSpaceProbeProvider);
  final root = (await ref.watch(storageRootProvider.future)).path;
  final settings = await ref.watch(downloadNetworkSettingsProvider.future);
  final engine = newEngine();
  final data = SpeechData(
    pack: pack,
    storageRoot: root,
    engine: engine,
    connectivity: connectivity,
    settings: settings,
    freeBytes: () => freeSpace.freeBytes(root),
  );
  ref.onDispose(() => unawaited(data.dispose().then((_) => engine.close())));
  await data.open();
  return data;
});

/// Where the speech data of a language stands, now and after every change.
final speechDataStateProvider = StreamProvider.family<SpeechDataState, String>((
  ref,
  language,
) async* {
  yield* (await ref.watch(speechDataProvider(language).future)).states;
});

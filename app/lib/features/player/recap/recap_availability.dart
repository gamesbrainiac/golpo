/// Whether the player has a Recap tab (add-book-summaries design D13).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_summaries_visibility.dart';

final _serverKnownProvider = StreamProvider.autoDispose<bool>((ref) async* {
  final record = await ref.watch(aiServerRecordProvider.future);
  yield* record.watchIsKnown();
});

/// True once a server and a model are set up. Withdrawing the consent keeps
/// the tab: the next request asks again (D14).
///
/// For someone who never opened the settings of the AI server this reads one
/// value of the library and leaves the secure storage of the device alone.
final recapAvailableProvider = Provider.autoDispose<bool>((ref) {
  if (!ref.watch(aiSummariesShownProvider)) return false;
  if (!(ref.watch(_serverKnownProvider).value ?? false)) return false;
  final setup = ref.watch(aiServerProvider).value;
  return setup?.address != null && setup?.modelName != null;
});

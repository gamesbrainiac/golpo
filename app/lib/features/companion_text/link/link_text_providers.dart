/// The state of one Link a text screen (add-companion-texts task 1.17):
/// the book, the texts on the device, and the screen's own search over the
/// enabled texts plugins.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The audiobook of the screen for [bookId].
final linkTextBookProvider = FutureProvider.autoDispose
    .family<LinkTextBook?, String>(
      (ref, bookId) => ref.watch(linkTextPortProvider).book(bookId),
    );

/// The texts on the device, live.
final linkTextDeviceProvider = StreamProvider.autoDispose
    .family<LinkTextDevice, String>(
      (ref, bookId) => ref.watch(linkTextPortProvider).watchDevice(bookId),
    );

/// The query controller of the screen (debounce, cancellation).
final linkTextQueryControllerProvider = Provider.autoDispose<QueryController>((
  ref,
) {
  final controller = QueryController(
    clock: ref.read(searchClockProvider),
    listener: ref.read(linkTextCoordinatorProvider).onQueryEvent,
  );
  ref.onDispose(controller.dispose);
  return controller;
});

/// The screen's search state, republished.
final linkTextStateProvider =
    NotifierProvider.autoDispose<LinkTextStateNotifier, SearchState>(
      LinkTextStateNotifier.new,
    );

class LinkTextStateNotifier extends Notifier<SearchState> {
  @override
  SearchState build() {
    final coordinator = ref.watch(linkTextCoordinatorProvider);
    final sub = coordinator.states.listen((s) => state = s);
    ref.onDispose(() => unawaited(sub.cancel()));
    return coordinator.state;
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/player/text/read_text_action.dart';
import 'package:golpo_core/golpo_core.dart' show UnlinkChoice;
import 'package:material_ui/material_ui.dart' show BuildContext;

/// The card's port: the app's `ServiceCompanionTextCardPort` over the
/// companion text composition of this scope (each call waits for it; task
/// 1.28). Tests override it.
final companionTextCardPortProvider = Provider<CompanionTextCardPort>(
  (ref) => DeferredCompanionTextCardPort(
    ref.watch(companionTextCompositionProvider.future),
  ),
);

/// The "Add a file" flow: the composition's `AddTextFileUseCase` over the
/// system picker and a `ServiceTextLinkGateway`, the same object the card
/// port calls. Tests override it.
final addTextFileProvider = Provider<AddTextFile>(
  (ref) =>
      DeferredAddTextFile(ref.watch(companionTextCompositionProvider.future)),
);

/// The card's live state for a book.
final companionCardStateProvider = StreamProvider.autoDispose
    .family<CompanionCardState, String>(
      (ref, bookId) => ref.watch(companionTextCardPortProvider).watch(bookId),
    );

/// Where Read goes: opens the player on the Text tab (tasks 2.15 and later).
/// Null until the reader exists; the card then says so.
final companionTextReadProvider =
    Provider<Future<void> Function(BuildContext context, String bookId)?>(
      (ref) =>
          (context, bookId) => readCompanionText(context, ref, bookId),
    );

/// UNWIRED: shows the unlinked state and answers every action with "not
/// available yet" (tests that need a card with no service).
final class UnwiredCompanionTextCardPort implements CompanionTextCardPort {
  /// The stub.
  const UnwiredCompanionTextCardPort();

  @override
  Stream<CompanionCardState> watch(String bookId) =>
      Stream.value(const CardUnlinked());

  @override
  Future<CardActionResult> findText(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> addFile(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> change(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> fixMissingFile(String bookId) async =>
      CardActionResult.notAvailable;

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) async =>
      CardActionResult.notAvailable;

  @override
  Future<void> cancel(String bookId) async {}

  @override
  Future<void> dismissError(String bookId) async {}
}

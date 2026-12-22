import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo_core/golpo_core.dart' show UnlinkChoice;

/// The card's port. Unwired by default: the task that constructs
/// `CompanionTextService` in the app overrides this with a port over it.
final companionTextCardPortProvider = Provider<CompanionTextCardPort>(
  (ref) => const UnwiredCompanionTextCardPort(),
);

/// The "Add a file" flow. Unwired by default; the wiring task overrides it
/// with an `AddTextFileUseCase` over `SystemTextFilePicker` and a
/// `ServiceTextLinkGateway`, and its port calls it (see `UnwiredAddTextFile`).
final addTextFileProvider = Provider<AddTextFile>(
  (ref) => const UnwiredAddTextFile(),
);

/// The card's live state for a book.
final companionCardStateProvider = StreamProvider.autoDispose
    .family<CompanionCardState, String>(
      (ref, bookId) => ref.watch(companionTextCardPortProvider).watch(bookId),
    );

/// Where Read goes: opens the player on the Text tab (tasks 2.15 and later).
/// Null until the reader exists; the card then says so.
final companionTextReadProvider = Provider<void Function(String bookId)?>(
  (ref) => null,
);

/// UNWIRED: shows the unlinked state and answers every action with "not
/// available yet". The wiring task must supply a port that builds
/// [CompanionCardState] from `CompanionTextService.linkOf` and `isFileMissing`
/// plus the link task's events, and runs link, replace, `reattachFile`,
/// `unlink` and cancel (with the file picker of 1.15 and screen of 1.17).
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

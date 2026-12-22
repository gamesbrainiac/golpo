// The card port over an [AddTextFile] for tests (task TXT-115): only "Add a
// file" is real; the other actions are what the unwired port answers.
import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo_core/golpo_core.dart' show UnlinkChoice;

class AddFileCardPort implements CompanionTextCardPort {
  AddFileCardPort(this.flow);

  final AddTextFile flow;

  @override
  Stream<CompanionCardState> watch(String bookId) => flow.watch(bookId);

  @override
  Future<CardActionResult> addFile(String bookId) => flow.run(bookId);

  @override
  Future<void> cancel(String bookId) => flow.cancel(bookId);

  @override
  Future<void> dismissError(String bookId) async => flow.dismissError(bookId);

  @override
  Future<CardActionResult> findText(String bookId) async =>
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
}

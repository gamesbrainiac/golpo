/// A picker for tests: answers with what the test sets and records its calls.
library;

import 'dart:async';

import 'package:golpo/platform/text_picker/text_file_picker.dart';

/// A fake [TextFilePicker].
class FakeTextFilePicker implements TextFilePicker {
  /// A picker that answers [next] (null: the user dismisses it).
  FakeTextFilePicker([this.next]);

  /// What the next [pick] answers.
  PickedTextFile? next;

  /// When set, [pick] waits for it first (a picker that is still open).
  Completer<void>? hold;

  /// How many times the picker was opened.
  int opened = 0;

  /// The files [discard] was called with.
  final discarded = <PickedTextFile>[];

  @override
  Future<PickedTextFile?> pick() async {
    opened++;
    await hold?.future;
    return next;
  }

  @override
  Future<void> discard(PickedTextFile file) async => discarded.add(file);
}

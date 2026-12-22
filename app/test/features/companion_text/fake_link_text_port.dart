// A fake of the Link a text screen's port (task TXT-117): holds the book and
// the device texts, records every action, answers as the test sets it, and
// can hold an action open (a double tap).
import 'dart:async';

import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_confirmations.dart';
import 'package:golpo/features/companion_text/link/link_text_port.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';

class FakeLinkTextPort implements LinkTextPort {
  FakeLinkTextPort({required this.theBook, LinkTextDevice? device})
    : _device = device ?? const LinkTextDevice();

  final LinkTextBook theBook;
  LinkTextDevice _device;
  final _changes = StreamController<LinkTextDevice>.broadcast();

  /// Every download choice, and every stored link as `textId:replace`.
  final downloads = <TextDownloadChoice>[];
  final linked = <String>[];
  var chooseFileCalls = 0;

  LinkTextResult downloadResult = const LinkTextDone('Downloading the text.');
  LinkTextResult linkResult = const LinkTextDone('Text linked.');
  CardActionResult chooseFileResult = CardActionResult.cancelled;

  /// When set, actions wait for it.
  Completer<void>? hold;

  void setDevice(LinkTextDevice device) {
    _device = device;
    _changes.add(device);
  }

  Future<void> close() => _changes.close();

  @override
  Future<LinkTextBook?> book(String bookId) async => theBook;

  @override
  Stream<LinkTextDevice> watchDevice(String bookId) async* {
    yield _device;
    yield* _changes.stream;
  }

  @override
  Future<LinkTextResult> linkStored(
    String textId,
    String bookId, {
    required bool replace,
  }) async {
    linked.add('$textId:$replace');
    await hold?.future;
    return linkResult;
  }

  @override
  Future<LinkTextResult> download(TextDownloadChoice choice) async {
    downloads.add(choice);
    await hold?.future;
    return downloadResult;
  }

  @override
  Future<CardActionResult> chooseFile(String bookId) async {
    chooseFileCalls++;
    return chooseFileResult;
  }
}

/// Answers the replace question as the test says and records it.
final class FakeConfirmations implements CompanionTextConfirmations {
  bool answer = true;
  final asked = <String>[];

  @override
  Future<bool> replace(CompanionTextLink current, PickedTextFile next) async {
    asked.add('${current.title} -> ${next.name}');
    return answer;
  }

  @override
  Future<bool> differentFile(CompanionTextLink current) async => true;
}

/// A stored text for the tests.
CompanionTextLink storedText(
  String id, {
  String title = 'Dracula',
  String authors = 'Bram Stoker',
  String? bookId,
  TextFormat format = TextFormat.epub,
  String? pluginId,
  String? itemId,
  int size = 1200000,
}) => CompanionTextLink(
  id: id,
  bookId: bookId,
  format: format,
  title: title,
  authors: authors,
  language: null,
  sourceKind: pluginId == null ? TextSourceKind.device : TextSourceKind.plugin,
  pluginId: pluginId,
  pluginItemId: itemId,
  size: size,
  sha256: 'x',
  convertedVersion: 1,
  wholeBookEstimate: false,
  importedAt: DateTime.utc(2026, 12, 22),
);

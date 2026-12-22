// A fake of the Companion text card's port for tests (task TXT-114): holds
// one state per book, records the calls, and lets a test hold an action open.
import 'dart:async';

import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo_core/golpo_core.dart' show UnlinkChoice;

class FakeCardPort implements CompanionTextCardPort {
  FakeCardPort([CompanionCardState initial = const CardUnlinked()])
    : _state = initial;

  CompanionCardState _state;

  /// The state the card shows now.
  CompanionCardState get currentState => _state;
  final _controller = StreamController<CompanionCardState>.broadcast();

  /// Every call, as "name" or "name:argument".
  final calls = <String>[];

  /// What actions answer.
  CardActionResult result = CardActionResult.done;

  /// When set, `unlink` waits for it (for the double-tap test).
  Completer<void>? hold;

  void emit(CompanionCardState state) {
    _state = state;
    _controller.add(state);
  }

  @override
  Stream<CompanionCardState> watch(String bookId) async* {
    yield _state;
    yield* _controller.stream;
  }

  Future<CardActionResult> _act(String call) async {
    calls.add(call);
    await hold?.future;
    return result;
  }

  @override
  Future<CardActionResult> findText(String bookId) => _act('findText');

  @override
  Future<CardActionResult> addFile(String bookId) => _act('addFile');

  @override
  Future<CardActionResult> change(String bookId) => _act('change');

  @override
  Future<CardActionResult> fixMissingFile(String bookId) => _act('fix');

  @override
  Future<CardActionResult> unlink(String bookId, UnlinkChoice choice) =>
      _act('unlink:${choice.name}');

  @override
  Future<void> cancel(String bookId) async => calls.add('cancel');

  @override
  Future<void> dismissError(String bookId) async {
    calls.add('dismiss');
    emit(const CardUnlinked());
  }
}

const dracula = LinkedTextView(
  title: 'Dracula',
  formatLabel: 'EPUB',
  sourceLabel: 'Project Gutenberg',
  sizeLabel: '1.1 MB',
  matchSummary: '24 of 24 audio chapters matched',
);

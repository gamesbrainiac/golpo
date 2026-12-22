// A link gateway for tests (task TXT-115): the test feeds progress and ends
// each run by hand, and sees whether the run was cancelled.
import 'dart:async';

import 'package:golpo/features/companion_text/add_file/add_text_file.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';

/// One run the gateway started.
class FakeLinkRun {
  FakeLinkRun(this.file, this.bookId);

  final PickedTextFile file;
  final String bookId;
  final _progress = StreamController<double?>.broadcast();
  final _result = Completer<TextLinkResult>();

  /// Whether the use case asked to cancel.
  bool cancelled = false;

  /// Reports [fraction].
  void progress(double? fraction) => _progress.add(fraction);

  /// Ends the run with [result].
  void finish(TextLinkResult result) {
    if (!_result.isCompleted) _result.complete(result);
  }
}

class FakeTextLinkGateway implements TextLinkGateway {
  /// When set, a run ends at once with it; otherwise the test calls
  /// [FakeLinkRun.finish].
  TextLinkResult? autoResult;

  /// Every run started.
  final runs = <FakeLinkRun>[];

  FakeLinkRun get last => runs.last;

  @override
  TextLinkRun start(
    PickedTextFile file, {
    required String bookId,
    bool replace = false,
  }) {
    final run = FakeLinkRun(file, bookId);
    runs.add(run);
    final auto = autoResult;
    if (auto != null) run.finish(auto);
    return TextLinkRun(
      progress: run._progress.stream,
      result: run._result.future.then((result) async {
        // Like the real task, a cancel ends it as cancelled.
        return run.cancelled && result is! TextLinked
            ? const TextLinkCancelled()
            : result;
      }),
      cancel: () {
        run.cancelled = true;
        run.finish(const TextLinkCancelled());
      },
    );
  }
}

/// The search by listening away from the main isolate: reading and searching
/// a whole book takes longer than a frame.
library;

import 'dart:async';
import 'dart:isolate';

import '../../model/text_cache_store.dart';
import '../../model/text_model.dart';
import '../../position/chapter_estimate.dart';
import '../../position/word_index.dart';
import '../heard_window.dart';
import '../listening_result.dart';
import '../listening_search.dart';
import '../listening_service.dart';

/// Searches the text whose chapters [store] keeps as [manifest] lists them
/// and [index] counts them. Each search has its own isolate, which ends with
/// the answer or, when the answer is no longer wanted, at once.
ListeningTextSearch isolateListeningSearch({
  required TextCacheStore store,
  required TextManifest manifest,
  required WordIndex index,
}) =>
    (heard, estimate, cancelled) =>
        _search(_Job(store, manifest, index, heard, estimate), cancelled);

final class _Job {
  _Job(this.store, this.manifest, this.index, this.heard, this.estimate);

  final TextCacheStore store;
  final TextManifest manifest;
  final WordIndex index;
  final HeardWindow heard;
  final ChapterEstimate? estimate;
}

Future<ListeningResult> _search(_Job job, Future<void> cancelled) async {
  final port = ReceivePort('golpo-listening');
  var wanted = true;
  Isolate? isolate;
  unawaited(
    cancelled.then((_) {
      wanted = false;
      isolate?.kill(priority: Isolate.immediate);
      port.close();
    }),
  );
  try {
    isolate = await Isolate.spawn(
      _main,
      (job, port.sendPort),
      onExit: port.sendPort,
      debugName: 'golpo-listening',
    );
    if (!wanted) {
      isolate.kill(priority: Isolate.immediate);
      return const ListeningNothing(ListeningNothingReason.cancelled);
    }
    await for (final message in port) {
      return message is ListeningResult
          ? message
          : const ListeningNothing(ListeningNothingReason.textUnreadable);
    }
    return const ListeningNothing(ListeningNothingReason.cancelled);
  } finally {
    port.close();
  }
}

Future<void> _main((_Job, SendPort) start) async {
  final (job, reply) = start;
  ListeningResult result;
  try {
    result = await findByListening(
      heard: job.heard,
      index: job.index,
      estimate: job.estimate,
      readChapter: (chapter) async =>
          switch (await job.store.readChapter(job.manifest, chapter)) {
            TextChapterReady(:final chapter) => chapter,
            TextChapterRebuildNeeded() => null,
          },
    );
  } on Object {
    // Not passed on: the error could quote the text or what was heard.
    result = const ListeningNothing(ListeningNothingReason.textUnreadable);
  }
  Isolate.exit(reply, result);
}

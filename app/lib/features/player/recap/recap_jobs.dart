/// The summaries that are being made (add-book-summaries task 3.5), and the
/// people and places that are being looked for (design D20). They belong to the
/// app and not to the tab: leaving the tab, the player or the book neither
/// stops nor loses one.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/settings/ai_server/ai_server_consent.dart';
import 'package:golpo/features/settings/ai_server/ai_server_controller.dart';
import 'package:golpo/features/settings/ai_server/ai_server_local_network.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// What was asked, and of which book. Without a subject: its people and places.
typedef RecapKey = (String bookId, SummarySubject? subject);

/// A [RecapKey] of a summary.
typedef RecapSummaryKey = (String bookId, SummarySubject subject);

/// Where a request stands. One that ended well is not here: its summary, or its
/// names, are stored and part of the `RecapView`.
sealed class RecapWork {
  const RecapWork();
}

/// It is being made, or waits for its turn or for the user's consent.
final class RecapRunning extends RecapWork {
  const RecapRunning([this.progress]);

  /// Null before the first request.
  final SummaryProgress? progress;
}

/// It gave no summary, or not all the names.
final class RecapEnded extends RecapWork {
  const RecapEnded(this.why, {this.mayHideRefusal = false, this.company});

  /// A [SummaryOutcome], or an error of the storage of the device or of the
  /// permission for the home network.
  final Object why;

  /// Whether the system may be keeping Golpo from the home network without
  /// saying so.
  final bool mayHideRefusal;

  /// The company of the server the request went to, null for a server of the
  /// user's own. Taken when the request began: the settings may change while
  /// it runs, and the error belongs to the server it went to.
  final AiCompany? company;
}

/// See the library comment.
final recapJobsProvider = NotifierProvider<RecapJobs, Map<RecapKey, RecapWork>>(
  RecapJobs.new,
);

final class _Run {
  void Function()? stopJob;
  bool isStopped = false;

  /// For names: a story was made meanwhile, perhaps of more than was heard when
  /// this began.
  bool looksAgain = false;
  AiCompany? company;

  void stop() {
    isStopped = true;
    stopJob?.call();
  }
}

/// See the library comment.
class RecapJobs extends Notifier<Map<RecapKey, RecapWork>> {
  final _runs = <RecapKey, _Run>{};

  @override
  Map<RecapKey, RecapWork> build() {
    ref.onDispose(() {
      for (final run in _runs.values) {
        run.stop();
      }
    });
    return const {};
  }

  /// Gets the summary of [subject], or without one the people and places of the
  /// book, unless that is being done already. Asks for
  /// the consent, and then for the home network, over [context] when that is
  /// needed; nothing is sent before. A question comes only while [isShown] says
  /// that the user still looks at the tab. Otherwise the request ends as after
  /// a no, and can be made again.
  ///
  /// After a story so far the names that are missing are looked for by
  /// themselves: it was the user who started that, and has agreed.
  Future<void> ask(
    BuildContext context,
    String bookId,
    SummarySubject? subject, {
    required bool Function() isShown,
    bool again = false,
  }) => _start((
    bookId,
    subject,
  ), (run, key) => _get(context, isShown, run, key, again: again));

  Future<void> _start(
    RecapKey key,
    Future<SummaryOutcome?> Function(_Run run, RecapKey key) work,
  ) async {
    if (_runs.containsKey(key)) return;
    final (bookId, subject) = key;
    final run = _runs[key] = _Run();
    _set(key, const RecapRunning());
    // Not `ref.listen`: that rests while nobody looks at the jobs.
    final container = ref.container;
    String? textId;
    final text = container.listen(recapTextIdProvider(bookId), (_, next) {
      if (!next.hasValue) return;
      // Removed with the book, by itself, or replaced by another one.
      if (textId != null && next.value != textId) run.stop();
      textId ??= next.value;
    }, fireImmediately: true);
    RecapEnded? ended;
    try {
      final why = await work(run, key);
      ended = why == null || why is SummaryReady
          ? null
          : await _explained(why, run);
    } on Object catch (error) {
      ended = await _explained(error, run);
    } finally {
      text.close();
      // Finished chapters are kept whatever became of the rest. The tab knows
      // of them before the request is over, so that nothing flickers.
      final view = ref.mounted ? await _renew(container, bookId) : null;
      _runs.remove(key);
      if ((subject?.kind == SummaryKind.storySoFar || run.looksAgain) &&
          ended == null &&
          !run.isStopped &&
          ref.mounted &&
          view != null &&
          !view.names.isComplete) {
        final names = (bookId, null);
        _runs[names]?.looksAgain = true;
        unawaited(_start(names, _lookForNames));
      }
      _set(key, ended);
    }
  }

  /// Reads again what there is to show. Null when that fails.
  static Future<RecapView?> _renew(
    ProviderContainer container,
    String bookId,
  ) async {
    final view = recapProvider(bookId);
    container.invalidate(view);
    final hold = container.listen(view, (_, _) {});
    try {
      return await container.read(view.future);
    } on Object {
      // The tab says so.
      return null;
    } finally {
      hold.close();
    }
  }

  /// Ends the request, and what it is doing at the server.
  void stop(RecapKey key) => _runs[key]?.stop();

  /// Takes the message of an ended request away.
  void dismiss(RecapKey key) {
    if (state[key] is RecapEnded) _set(key, null);
  }

  /// [_get] without questions, for what follows a story.
  Future<SummaryOutcome?> _lookForNames(_Run run, RecapKey key) async {
    final service = await ref.read(summaryServiceProvider.future);
    final setup = await ref.read(aiServerProvider.future);
    run.company = AiCompany.forAddress(setup.address);
    return _run(service, run, key, false);
  }

  Future<SummaryOutcome?> _get(
    BuildContext context,
    bool Function() isShown,
    _Run run,
    RecapKey key, {
    required bool again,
  }) async {
    final service = await ref.read(summaryServiceProvider.future);
    final setup = await ref.read(aiServerProvider.future);
    run.company = AiCompany.forAddress(setup.address);
    // With a consent only the home network can be left to ask for.
    if (setup.model != null && !run.isStopped) {
      if (!context.mounted ||
          await summaryModelAfterConsent(context, canAsk: isShown) == null) {
        return const SummaryNeedsConsent();
      }
    }
    final first = await _run(service, run, key, again);
    if (first is! SummaryNeedsConsent || run.isStopped || !context.mounted) {
      return first;
    }
    if (await summaryModelAfterConsent(context, canAsk: isShown) == null) {
      return first;
    }
    return _run(service, run, key, again);
  }

  Future<SummaryOutcome?> _run(
    SummaryService service,
    _Run run,
    RecapKey key,
    bool again,
  ) async {
    if (run.isStopped) return const SummaryStopped();
    final (bookId, subject) = key;
    final Stream<SummaryProgress> progress;
    final Future<SummaryOutcome?> outcome;
    if (subject == null) {
      final job = service.findNames(bookId);
      run.stopJob = job.stop;
      (progress, outcome) = (job.progressChanges, job.outcome);
    } else {
      final job = service.summarise(bookId, subject, again: again);
      run.stopJob = job.stop;
      (progress, outcome) = (job.progressChanges, job.outcome);
    }
    var done = 0;
    final changes = progress.listen((now) {
      _set(key, RecapRunning(now));
      // The names of a chapter are in the list as soon as they are found.
      if (subject == null && now.done > done && ref.mounted) {
        ref.invalidate(recapProvider(bookId));
      }
      done = now.done;
    });
    try {
      return await outcome;
    } finally {
      unawaited(changes.cancel());
    }
  }

  Future<RecapEnded> _explained(Object why, _Run run) async {
    final failure = switch (why) {
      SummaryServerFailed(:final failure) => failure,
      AiServerException(:final failure) => failure,
      _ => null,
    };
    final company = run.company;
    if (failure == null || !ref.mounted) {
      return RecapEnded(why, company: company);
    }
    try {
      final address = (await ref.read(aiServerProvider.future)).address;
      return RecapEnded(
        why,
        mayHideRefusal:
            address != null &&
            await mayHideRefusal(ref.container, address, failure),
        company: company,
      );
    } on Object {
      return RecapEnded(why, company: company);
    }
  }

  void _set(RecapKey key, RecapWork? work) {
    if (!ref.mounted) return;
    state = {
      for (final MapEntry(key: k, value: v) in state.entries)
        if (k != key) k: v,
      key: ?work,
    };
  }
}

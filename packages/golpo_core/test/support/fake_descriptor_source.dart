import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

/// A [DescriptorSource] for refresh tests (task 3.10): answers from
/// [answers] in order (the last one repeats), or with a transient failure
/// when there are none. Set [gate] to hold every answer until it completes.
final class FakeDescriptorSource implements DescriptorSource {
  /// Answers given in order; the last repeats.
  final List<DescriptorFetch> answers = [];

  /// Entry ids of every call, in order.
  final List<String> calls = [];

  /// Tokens of every call, in order.
  final List<CancelToken> tokens = [];

  /// Runs at each call before it answers (a test records the engine here).
  void Function(DownloadEntry entry)? onCall;

  /// When set, every answer waits for it.
  Completer<void>? gate;

  /// When set, a call throws this instead of answering.
  Object? throws;

  /// Answers [descriptor] from now on.
  void answer(DownloadDescriptor descriptor) => answers
    ..clear()
    ..add(DescriptorFetched(descriptor));

  /// Fails with [error] from now on.
  void failWith(
    DescriptorFetchError error, {
    bool pluginHasAccount = true,
    bool pluginNetworkError = false,
  }) => answers
    ..clear()
    ..add(
      DescriptorFetchFailed(
        error,
        pluginHasAccount: pluginHasAccount,
        pluginNetworkError: pluginNetworkError,
      ),
    );

  @override
  Future<DescriptorFetch> fetch(DownloadEntry entry, CancelToken cancel) async {
    final index = calls.length;
    calls.add(entry.id);
    tokens.add(cancel);
    onCall?.call(entry);
    await gate?.future;
    final thrown = throws;
    if (thrown != null) throw thrown;
    if (answers.isEmpty) {
      return const DescriptorFetchFailed(DescriptorFetchError.transient);
    }
    return answers[index < answers.length ? index : answers.length - 1];
  }
}

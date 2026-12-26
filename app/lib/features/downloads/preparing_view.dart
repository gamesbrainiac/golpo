/// What a preparing download shows, on the Downloads row and on the plugin
/// book screen (add-librivox-debrid task 7.4, design D15): one detail line
/// of fixed host text, a progress bar (determinate when the provider's
/// progress is known, else indeterminate), and the time waited.
///
/// The provider label and the plugin name only fill slots of the fixed
/// sentences of [PreparingStrings]; they are drawn as plain [Text] and never
/// reach a notification, a log or an error message.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the device has no network now (the offline sentence replaces the
/// detail line while it is true). Follows [searchConnectivityProvider].
final preparingOfflineProvider = StreamProvider.autoDispose<bool>((ref) async* {
  final connectivity = ref.watch(searchConnectivityProvider);
  yield !connectivity.isOnline;
  yield* connectivity.changes.map((online) => !online);
});

/// How long a preparing download that began at `since` has waited, read
/// from `clock` now and again every 20 seconds, so "Waiting {m} min" keeps
/// up while nothing else changes (offline, or between two polls). The timer
/// lives only while a row or a book screen watches it.
final preparingWaitedProvider = StreamProvider.autoDispose
    .family<Duration, ({Clock clock, DateTime since})>((ref, key) {
      final (:clock, :since) = key;
      final controller = StreamController<Duration>();
      Duration waited() {
        final d = clock.now().difference(since);
        return d.isNegative ? Duration.zero : d;
      }

      controller.add(waited());
      final timer = clock.scheduleRepeating(
        const Duration(seconds: 20),
        () => controller.add(waited()),
      );
      ref.onDispose(() {
        timer.cancel();
        unawaited(controller.close());
      });
      return controller.stream;
    });

/// The key of the progress bar of the preparing entry with [id].
ValueKey<String> preparingProgressKey(String id) =>
    ValueKey('preparing-progress:$id');

/// The key of the detail line of the preparing entry with [id].
ValueKey<String> preparingDetailKey(String id) =>
    ValueKey('preparing-detail:$id');

/// The key of the time-waited line of the preparing entry with [id].
ValueKey<String> preparingWaitedKey(String id) =>
    ValueKey('preparing-waited:$id');

/// The spoken sentence of a preparing download: the detail line and the time
/// waited (the percent is in the detail line).
String preparingSpoken({
  required String pluginName,
  required PreparingDetail? detail,
  required Duration waited,
  required bool offline,
}) =>
    '${PreparingStrings.detailLine(pluginName: pluginName, detail: detail, isOffline: offline)} '
    '${PreparingStrings.waited(waited)}.';

/// The three lines under a preparing download's status line.
class PreparingLines extends StatelessWidget {
  const PreparingLines({
    required this.id,
    required this.pluginName,
    required this.detail,
    required this.waited,
    required this.offline,
    super.key,
  });

  /// Names the keys of the lines.
  final String id;

  /// The plugin's manifest name (clipped by the caller).
  final String pluginName;
  final PreparingDetail? detail;
  final Duration waited;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final percent = detail?.percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            PreparingStrings.detailLine(
              pluginName: pluginName,
              detail: detail,
              isOffline: offline,
            ),
            key: preparingDetailKey(id),
            style: small,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          // Silent: the detail line above it says the percent. Left on its own
          // the bar adds a bare "0" before that sentence (task 7.6).
          child: ExcludeSemantics(
            child: LinearProgressIndicator(
              key: preparingProgressKey(id),
              // Indeterminate without a fraction; it stands still (an empty
              // track) when the system asks for reduced motion.
              value: percent != null
                  ? percent / 100
                  : (MediaQuery.disableAnimationsOf(context) ? 0 : null),
              minHeight: 6,
            ),
          ),
        ),
        Text(
          PreparingStrings.waited(waited),
          key: preparingWaitedKey(id),
          style: small,
        ),
      ],
    );
  }
}

/// The lines of a preparing download on the plugin book screen, under the
/// status line "Preparing download": reads the network and the clock itself,
/// and redraws at every poll (the screen is rebuilt with each new outcome).
class PreparingBlock extends ConsumerWidget {
  const PreparingBlock({
    required this.id,
    required this.pluginName,
    required this.outcome,
    super.key,
  });

  /// Names the keys of the lines (the screen uses the item id).
  final String id;
  final String pluginName;
  final DownloadPreparing outcome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clock = ref.watch(searchClockProvider);
    final waited =
        ref
            .watch(
              preparingWaitedProvider((clock: clock, since: outcome.since)),
            )
            .value ??
        clock.now().difference(outcome.since);
    return PreparingLines(
      id: id,
      pluginName: pluginName,
      detail: outcome.preparing,
      waited: waited.isNegative ? Duration.zero : waited,
      offline: ref.watch(preparingOfflineProvider).value ?? false,
    );
  }
}

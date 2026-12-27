/// What a preparing download shows, on the Downloads row and on the plugin
/// book screen (add-librivox-debrid task 7.4, design D15): one detail line
/// of fixed host text, a progress bar (determinate when the provider's
/// progress is known, else indeterminate), and the time waited; and, once
/// the percent has stood still for a while, one more sentence that points to
/// the plugin's settings (task 7.9).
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

/// Whether the preparing download has stood still long enough to point to the
/// plugin's settings ([preparingStandsStill]), read again as time passes.
/// Never while offline: nothing can change then. Call it in a build only.
bool watchPreparingStandstill(
  WidgetRef ref, {
  required Clock clock,
  required PreparingDetail? detail,
  required DateTime? figureSince,
}) {
  if (figureSince == null) return false;
  if (ref.watch(preparingOfflineProvider).value ?? false) return false;
  ref.watch(preparingWaitedProvider((clock: clock, since: figureSince)));
  return preparingStandsStill(
    detail,
    figureSince: figureSince,
    now: clock.now(),
  );
}

/// The key of the progress bar of the preparing entry with [id].
ValueKey<String> preparingProgressKey(String id) =>
    ValueKey('preparing-progress:$id');

/// The key of the detail line of the preparing entry with [id].
ValueKey<String> preparingDetailKey(String id) =>
    ValueKey('preparing-detail:$id');

/// The key of the time-waited line of the preparing entry with [id].
ValueKey<String> preparingWaitedKey(String id) =>
    ValueKey('preparing-waited:$id');

/// The key of the sentence about the settings of the entry with [id].
ValueKey<String> preparingStandstillKey(String id) =>
    ValueKey('preparing-standstill:$id');

/// The spoken sentence of a preparing download: the detail line, the time
/// waited (the percent is in the detail line) and, when it [standsStill],
/// the sentence about the settings.
String preparingSpoken({
  required String pluginName,
  required PreparingDetail? detail,
  required Duration waited,
  required bool offline,
  bool standsStill = false,
}) =>
    '${PreparingStrings.detailLine(pluginName: pluginName, detail: detail, isOffline: offline)} '
    '${PreparingStrings.waited(waited)}.'
    '${standsStill ? ' ${PreparingStrings.standstill(pluginName)}' : ''}';

/// The lines under a preparing download's status line.
class PreparingLines extends StatelessWidget {
  const PreparingLines({
    required this.id,
    required this.pluginName,
    required this.detail,
    required this.waited,
    required this.offline,
    this.standsStill = false,
    super.key,
  });

  /// Names the keys of the lines.
  final String id;

  /// The plugin's manifest name (clipped by the caller).
  final String pluginName;
  final PreparingDetail? detail;
  final Duration waited;
  final bool offline;

  /// Whether to add the sentence about the plugin's settings (the caller
  /// shows the "Plugin settings" button with it).
  final bool standsStill;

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
        if (standsStill)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              PreparingStrings.standstill(pluginName),
              key: preparingStandstillKey(id),
              style: small,
            ),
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
      standsStill: watchPreparingStandstill(
        ref,
        clock: clock,
        detail: outcome.preparing,
        figureSince: outcome.figureSince,
      ),
    );
  }
}

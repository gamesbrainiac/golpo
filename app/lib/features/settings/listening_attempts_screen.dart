// Settings > Last attempts (locate-by-listening task 6.5): why listening found
// the place in one book and not in another, to read and to copy.
import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/features/settings/listening_attempts_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Path (under Settings) of the page of the section.
const listeningRoutePath = 'finding-your-place';
const listeningLocation = '${AppRoutes.settings}/$listeningRoutePath';

/// Route name and path (below that page) of the screen.
const listeningAttemptsRouteName = 'listeningAttempts';
const listeningAttemptsRoutePath = 'listening-attempts';
const listeningAttemptsLocation =
    '$listeningLocation/$listeningAttemptsRoutePath';

/// Keys for tests.
const listeningAttemptsRowKey = ValueKey('listening-attempts-row');
const listeningAttemptsBackKey = ValueKey('listening-attempts-back');
const listeningAttemptsCopyKey = ValueKey('listening-attempts-copy');
const listeningAttemptsListKey = ValueKey('listening-attempts-list');

/// Name and version of the system, for the copied text. Tests replace it.
final listeningSystemVersionProvider = Provider<String>(
  (ref) => '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
);

/// The entry beside the switch.
class ListeningAttemptsRow extends StatelessWidget {
  const ListeningAttemptsRow({super.key});

  @override
  Widget build(BuildContext context) {
    void open() => unawaited(context.push(listeningAttemptsLocation));
    return Semantics(
      button: true,
      label: listeningAttemptsLabel,
      container: true,
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        key: listeningAttemptsRowKey,
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: const Row(
            children: [
              Expanded(child: Text(listeningAttemptsLabel)),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// The list.
class ListeningAttemptsScreen extends ConsumerWidget {
  const ListeningAttemptsScreen({super.key});

  Future<void> _copy(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var message = listeningAttemptsCopied;
    try {
      await Clipboard.setData(
        ClipboardData(
          text: attemptsCopyText(
            ref.read(listeningAttemptLogProvider).attempts,
            app: ref.read(appInfoProvider),
            system: ref.read(listeningSystemVersionProvider),
          ),
        ),
      );
    } on Object {
      message = listeningAttemptsCopyFailed;
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attempts = ref.watch(listeningAttemptsProvider);
    final theme = Theme.of(context);
    return PlaceholderScreen(
      title: listeningAttemptsLabel,
      leading: IconButton(
        key: listeningAttemptsBackKey,
        tooltip: 'Back',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.arrow_back),
        onPressed: () =>
            context.canPop() ? context.pop() : context.go(listeningLocation),
      ),
      children: [
        Expanded(
          child: CoveredListView(
            key: listeningAttemptsListKey,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  listeningAttemptsSentence,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              if (attempts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(listeningAttemptsEmpty),
                )
              else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    button: true,
                    container: true,
                    label: listeningAttemptsCopySpoken,
                    excludeSemantics: true,
                    onTap: () => unawaited(_copy(context, ref)),
                    child: TextButton.icon(
                      key: listeningAttemptsCopyKey,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      icon: const Icon(Icons.copy),
                      label: const Text(listeningAttemptsCopy),
                      onPressed: () => unawaited(_copy(context, ref)),
                    ),
                  ),
                ),
              for (final attempt in attempts) _Attempt(attempt),
            ],
          ),
        ),
      ],
    );
  }
}

/// One attempt, read by a screen reader as one node.
class _Attempt extends StatelessWidget {
  const _Attempt(this.attempt);

  final ListeningAttempt attempt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(attemptResultText(attempt), style: theme.textTheme.titleSmall),
            Text(attemptTimeText(attempt), style: theme.textTheme.bodySmall),
            for (final line in attemptLines(attempt)) Text(line),
          ],
        ),
      ),
    );
  }
}

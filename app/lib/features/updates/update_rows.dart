import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/updates/update_banner.dart';
import 'package:golpo/features/updates/update_check_state.dart';
import 'package:golpo/features/updates/update_controller.dart';
import 'package:golpo/features/updates/update_text.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the rows, for tests.
const updateSwitchKey = ValueKey('update-switch');
const updateStatusKey = ValueKey('update-status');
const updateLastCheckedKey = ValueKey('update-last-checked');
const updateCheckNowKey = ValueKey('update-check-now');
const updateRowDownloadKey = ValueKey('update-row-download');

/// Smallest target: 48 dp (the Android rule; above the 44 pt minimum).
const double _minTarget = 48;

/// The open edition's update rows of About: the "Check for updates" switch,
/// the status ("Up to date", "Version X available", "Could not check right
/// now"), the last check time and "Check now". Built only behind
/// `updateChecksCompiledIn` and for the open flavour; empty when the build
/// has no releases repository.
class UpdateRows extends ConsumerWidget {
  const UpdateRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(updateControllerProvider).value;
    if (status == null || !status.hasChecker) return const SizedBox.shrink();
    final controller = ref.read(updateControllerProvider.notifier);
    final theme = Theme.of(context);
    final result = status.result;
    final available = status.available;
    final statusText = switch ((status, result)) {
      (UpdateStatus(enabled: false), _) => updateStatusOff,
      (UpdateStatus(checking: true), _) => updateStatusChecking,
      (_, UpdateAvailable(:final version)) => updateStatusAvailable(version),
      (_, UpdateCheckFailed() || UpdateCheckOffline()) ||
      (_, UpdateCheckRateLimited()) => updateStatusFailed,
      (UpdateStatus(manual: true), UpToDate() || NoReleaseYet()) =>
        updateStatusLatest,
      _ => updateStatusUpToDate,
    };
    final last = status.lastChecked;
    final lastText = last == null
        ? null
        : _formatTime(context, ref.read(updateLocalTimeProvider)(last));
    final lastLine = updateLastChecked(lastText);
    void toggle() => unawaited(controller.setEnabled(enabled: !status.enabled));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          key: updateSwitchKey,
          container: true,
          toggled: status.enabled,
          label: updateSwitchTitle,
          hint: updateSwitchSubtitle,
          excludeSemantics: true,
          onTap: toggle,
          child: InkWell(
            onTap: toggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _minTarget),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(updateSwitchTitle),
                          Text(
                            updateSwitchSubtitle,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Switch(
                      value: status.enabled,
                      onChanged: (_) => toggle(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Semantics(
          container: true,
          liveRegion: true,
          label: '$updateStatusLabel: $statusText. $lastLine',
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(statusText, key: updateStatusKey),
                  Text(
                    lastLine,
                    key: updateLastCheckedKey,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
        Wrap(
          children: [
            if (available != null)
              TextButton(
                key: updateRowDownloadKey,
                style: TextButton.styleFrom(
                  minimumSize: const Size(_minTarget, _minTarget),
                ),
                onPressed: () =>
                    unawaited(downloadUpdate(context, controller, available)),
                child: const Text(updateDownloadLabel),
              ),
            TextButton(
              key: updateCheckNowKey,
              style: TextButton.styleFrom(
                minimumSize: const Size(_minTarget, _minTarget),
              ),
              onPressed: status.enabled && !status.checking
                  ? () => unawaited(controller.checkNow())
                  : null,
              child: const Text(updateCheckNowLabel),
            ),
          ],
        ),
      ],
    );
  }

  static String _formatTime(BuildContext context, DateTime time) {
    final l10n = MaterialLocalizations.of(context);
    return '${l10n.formatShortDate(time)}, '
        '${l10n.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
  }
}

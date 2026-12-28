import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/features/settings/notifications_controller.dart';
import 'package:golpo/features/settings/notifications_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const sleepTimerNotificationsSwitchKey = ValueKey(
  'notifications-sleep-timer-switch',
);
const downloadProgressNotificationsSwitchKey = ValueKey(
  'notifications-download-progress-switch',
);
const downloadFinishedNotificationsSwitchKey = ValueKey(
  'notifications-download-finished-switch',
);
const downloadAttentionNotificationsSwitchKey = ValueKey(
  'notifications-download-attention-switch',
);
const notificationsBlockedHintKey = ValueKey('notifications-blocked-hint');

/// Key of the line that says why there is no "Download progress" switch.
const downloadProgressAbsentKey = ValueKey('download-progress-absent');

/// Smallest target of a switch row: 48, which meets the 44 pt minimum of the
/// spec (sleep-timer, "Switch is accessible") and Android's 48 dp.
const double _minTarget = 48;

/// The Settings section for notification types: "Sleep timer" (spec
/// sleep-timer, "Sleep timer notification setting") and the three download
/// types "Download progress", "Download finished" and "Needs attention" (spec
/// downloads, "Download notification settings"). Every switch is on by
/// default. When the system blocks notifications for Golpo the section shows
/// a text hint only, no button.
class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final values = ref.watch(notificationsSettingsProvider).value;
    final controller = ref.read(notificationsSettingsProvider.notifier);
    // No Live Activity in this install: the progress switch would promise a
    // surface outside the app that does not exist, so it is not offered.
    final noProgressOutside = ref.watch(liveActivityUnsupportedProvider);
    // Every switch is on by default, also before the stored value is read.
    final sleep = values?.sleepTimer ?? true;
    bool download(DownloadNotificationType type) =>
        values?.downloadOn(type) ?? true;
    Widget downloadSwitch(
      DownloadNotificationType type,
      Key key,
      String title,
      String subtitle,
      String label,
    ) => _NotificationSwitch(
      switchKey: key,
      title: title,
      subtitle: subtitle,
      label: label,
      on: download(type),
      onChanged: ({required on}) =>
          unawaited(controller.setDownloadType(type, on: on)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Semantics(
            header: true,
            child: Text(
              notificationsHeading,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        _NotificationSwitch(
          switchKey: sleepTimerNotificationsSwitchKey,
          title: sleepTimerNotificationsTitle,
          subtitle: sleepTimerNotificationsSubtitle,
          label: sleepTimerNotificationsLabel,
          // Read as the hint when the system refuses notifications.
          hint: (values?.blockedBySystem ?? false)
              ? notificationsBlockedHint
              : null,
          on: sleep,
          onChanged: ({required on}) =>
              unawaited(controller.setSleepTimer(on: on)),
        ),
        if (noProgressOutside)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              downloadProgressAbsentLine,
              key: downloadProgressAbsentKey,
              style: theme.textTheme.bodySmall,
            ),
          )
        else
          downloadSwitch(
            DownloadNotificationType.progress,
            downloadProgressNotificationsSwitchKey,
            downloadProgressNotificationsTitle,
            downloadProgressNotificationsSubtitle,
            downloadProgressNotificationsLabel,
          ),
        downloadSwitch(
          DownloadNotificationType.finished,
          downloadFinishedNotificationsSwitchKey,
          downloadFinishedNotificationsTitle,
          downloadFinishedNotificationsSubtitle,
          downloadFinishedNotificationsLabel,
        ),
        downloadSwitch(
          DownloadNotificationType.attention,
          downloadAttentionNotificationsSwitchKey,
          downloadAttentionNotificationsTitle,
          downloadAttentionNotificationsSubtitle,
          downloadAttentionNotificationsLabel,
        ),
        if ((values?.blockedBySystem ?? false) &&
            (sleep || DownloadNotificationType.values.any(download)))
          Semantics(
            liveRegion: true,
            child: Text(
              notificationsBlockedHint,
              key: notificationsBlockedHintKey,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// One labelled switch row: one semantics node with the state, a 44 pt row.
class _NotificationSwitch extends StatelessWidget {
  const _NotificationSwitch({
    required this.switchKey,
    required this.title,
    required this.subtitle,
    required this.label,
    required this.on,
    required this.onChanged,
    this.hint,
  });

  final Key switchKey;
  final String title;
  final String subtitle;
  final String label;

  /// What a screen reader adds after the state; the subtitle when null.
  final String? hint;
  final bool on;
  final void Function({required bool on}) onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void toggle() => onChanged(on: !on);
    return Semantics(
      key: switchKey,
      container: true,
      toggled: on,
      label: label,
      hint: hint ?? subtitle,
      excludeSemantics: true,
      onTap: toggle,
      child: InkWell(
        onTap: toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minTarget),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title),
                    Text(subtitle, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ExcludeSemantics(
                child: Switch(value: on, onChanged: (_) => toggle()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/notifications_controller.dart';
import 'package:golpo/features/settings/notifications_text.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the parts of the section, for tests.
const sleepTimerNotificationsSwitchKey = ValueKey(
  'notifications-sleep-timer-switch',
);
const notificationsBlockedHintKey = ValueKey('notifications-blocked-hint');

/// Smallest target: 44 pt (the iOS minimum; Android's 48 dp is met by the row).
const double _minTarget = 44;

/// The Settings section for notification types. It holds one switch today,
/// "Sleep timer" (spec sleep-timer, "Sleep timer notification setting").
class NotificationsSection extends ConsumerWidget {
  const NotificationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final values = ref.watch(notificationsSettingsProvider).value;
    final controller = ref.read(notificationsSettingsProvider.notifier);
    // The switch is on by default, also before the stored value is read.
    final on = values?.sleepTimer ?? true;
    void toggle() => unawaited(controller.setSleepTimer(on: !on));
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
        Semantics(
          key: sleepTimerNotificationsSwitchKey,
          container: true,
          toggled: on,
          label: sleepTimerNotificationsLabel,
          hint: sleepTimerNotificationsSubtitle,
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
                        const Text(sleepTimerNotificationsTitle),
                        Text(
                          sleepTimerNotificationsSubtitle,
                          style: theme.textTheme.bodySmall,
                        ),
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
        ),
        if (on && (values?.blockedBySystem ?? false))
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

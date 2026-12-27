import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const logOptionsKey = ValueKey('plugin-log-options');
const logDetailedKey = ValueKey('plugin-log-detailed');
const logExportKey = ValueKey('plugin-log-export');
const logClearKey = ValueKey('plugin-log-clear');

/// The detailed log switch, export and clear, each with what it means. Closed
/// at first, so that the entries are near the top at any text size; the
/// closed row says when the detailed log is on.
class LogOptions extends ConsumerWidget {
  const LogOptions({
    super.key,
    required this.pluginId,
    required this.onExport,
    required this.onClear,
    required this.say,
  });

  final String pluginId;

  /// Null while it runs.
  final VoidCallback? onExport;
  final VoidCallback? onClear;
  final void Function(String text) say;

  Future<void> _setDetailed(WidgetRef ref, bool on) async {
    try {
      await ref.read(pluginLogPortProvider).setDetailedLog(pluginId, on: on);
    } on Object {
      say(logDetailedFailedText);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final muted = theme.textTheme.bodySmall?.copyWith(color: palette.muted);
    final until = ref.watch(pluginDetailedLogProvider(pluginId)).value;
    const target = Size(48, 48);
    // Its own Material: a page that slides over this one paints a colour
    // between the tiles and theirs.
    return Material(
      type: MaterialType.transparency,
      child: ExpansionTile(
        key: logOptionsKey,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: GolpoSpacing.md),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: const Text(logOptionsTitle),
        subtitle: Text(logOptionsSummary(until), style: muted),
        children: [
          SwitchListTile(
            key: logDetailedKey,
            contentPadding: EdgeInsets.zero,
            title: const Text(logDetailedTitle),
            subtitle: Text(
              '${logDetailedState(until)}. $logDetailedMeaning',
              style: muted,
            ),
            value: until != null,
            onChanged: (on) => unawaited(_setDetailed(ref, on)),
          ),
          const SizedBox(height: GolpoSpacing.sm),
          Text(logExportNote, style: muted),
          const SizedBox(height: GolpoSpacing.sm),
          Wrap(
            spacing: GolpoSpacing.sm,
            runSpacing: GolpoSpacing.sm,
            children: [
              OutlinedButton.icon(
                key: logExportKey,
                style: OutlinedButton.styleFrom(minimumSize: target),
                icon: const Icon(Icons.ios_share),
                label: const Text(logExportLabel),
                onPressed: onExport,
              ),
              OutlinedButton.icon(
                key: logClearKey,
                style: OutlinedButton.styleFrom(minimumSize: target),
                icon: const Icon(Icons.delete_outline),
                label: const Text(logClearLabel),
                onPressed: onClear,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

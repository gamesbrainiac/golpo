import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

// Settings > Acquisition history (add-search-and-downloads, task 2.16; spec
// book-acquisition "Acquisition audit record": history survives plugin
// removal and is readable under Settings). Every record of every plugin,
// newest first, grouped by plugin name. A removed plugin keeps its group,
// headed with the stored name and "(removed)".

const acquisitionHistoryRoutePath = 'acquisition-history';
const acquisitionHistoryRouteName = 'acquisitionHistory';
const acquisitionHistoryLocation =
    '${AppRoutes.settings}/$acquisitionHistoryRoutePath';

const acquisitionHistoryRowKey = ValueKey('acquisition-history-settings-row');
const acquisitionHistoryBackKey = ValueKey('acquisition-history-back');
const acquisitionHistoryEmptyKey = ValueKey('acquisition-history-empty');
const acquisitionHistoryAllMoreKey = ValueKey('acquisition-history-all-more');

/// Heading suffix for a plugin group whose plugin is no longer installed.
const removedPluginSuffix = ' (removed)';

/// Shown when the store holds no record at all.
const acquisitionHistoryEmptyText =
    'No acquisitions yet. Each credit purchase and failed attempt is listed '
    'here, and stays after its plugin is removed.';

/// Every acquisition record of every plugin, newest first (the store's own
/// order). Reads the store's list with no filter, so removed plugins included.
final allAcquisitionRecordsProvider =
    FutureProvider.autoDispose<List<AcquisitionAttempt>>((ref) async {
      final services = await ref.watch(acquisitionServicesProvider.future);
      return services.audit.list();
    });

/// The Settings row that opens the history. Placed after the Plugins row.
class AcquisitionHistorySettingsSection extends StatelessWidget {
  const AcquisitionHistorySettingsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: acquisitionHeading,
      container: true,
      excludeSemantics: true,
      onTap: () => unawaited(context.push(acquisitionHistoryLocation)),
      child: InkWell(
        key: acquisitionHistoryRowKey,
        onTap: () => unawaited(context.push(acquisitionHistoryLocation)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: const Row(
            children: [
              Expanded(child: Text(acquisitionHeading)),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings > Acquisition history: the records of all plugins, grouped.
class AcquisitionHistoryScreen extends StatelessWidget {
  const AcquisitionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PlaceholderScreen(
      title: acquisitionHeading,
      leading: IconButton(
        key: acquisitionHistoryBackKey,
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _back(context),
      ),
      children: [Expanded(child: _Body())],
    );
  }

  void _back(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.settings);
    }
  }
}

class _Body extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(allAcquisitionRecordsProvider);
    final installed = ref.watch(installedPluginsProvider).value;
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final now = ref.watch(pluginDetailNowProvider)();

    final all = [...?records.value]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    if (all.isEmpty) {
      return ListView(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: GolpoSpacing.xxl),
            child: Text(
              acquisitionHistoryEmptyText,
              key: acquisitionHistoryEmptyKey,
              style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
            ),
          ),
        ],
      );
    }

    final shown = all
        .take(AcquisitionHistoryLimits.maxListedInSettings)
        .toList();
    // Groups in the order of their newest record; records newest first.
    final groups = <String, List<AcquisitionAttempt>>{};
    for (final a in shown) {
      groups.putIfAbsent(a.pluginId, () => []).add(a);
    }

    return ListView(
      key: const ValueKey('acquisition-history-list'),
      children: [
        for (final entry in groups.entries)
          _Group(
            pluginId: entry.key,
            records: entry.value,
            // Unknown while the installed list loads: not called removed.
            removed:
                installed != null &&
                !installed.any((p) => p.pluginId == entry.key),
            now: now,
          ),
        if (all.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.xs),
            child: Text(
              acquisitionMoreText(shown.length, all.length),
              key: acquisitionHistoryAllMoreKey,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
            ),
          ),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.pluginId,
    required this.records,
    required this.removed,
    required this.now,
  });

  final String pluginId;
  final List<AcquisitionAttempt> records;
  final bool removed;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final stored = records.first.pluginName;
    final name = stored.isEmpty ? pluginId : stored;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: GolpoSpacing.xxl,
            bottom: GolpoSpacing.md,
          ),
          child: Semantics(
            header: true,
            child: Text(
              removed ? '$name$removedPluginSuffix' : name,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ),
        for (final a in records)
          Padding(
            padding: const EdgeInsets.only(bottom: GolpoSpacing.sm),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(GolpoSpacing.xxl),
              ),
              child: Padding(
                padding: const EdgeInsets.all(GolpoSpacing.lg),
                // One node for a screen reader: the sentence, nothing else.
                child: Semantics(
                  key: acquisitionRecordKey(a.id),
                  container: true,
                  label: acquisitionRecordSentence(a, now),
                  excludeSemantics: true,
                  child: Text(
                    acquisitionRecordSentence(a, now),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

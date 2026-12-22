import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the history section's parts, for tests.
const acquisitionHistoryKey = ValueKey('plugin-acquisition-history');
const acquisitionHistoryMoreKey = ValueKey('plugin-acquisition-history-more');
ValueKey<String> acquisitionRecordKey(String id) =>
    ValueKey('plugin-acquisition-record-$id');

/// The acquisition records of one plugin, as the audit store lists them.
/// Records survive plugin removal, so the family is keyed by plugin id only.
final pluginAcquisitionHistoryProvider = FutureProvider.autoDispose
    .family<List<AcquisitionAttempt>, String>((ref, pluginId) async {
      final services = await ref.watch(acquisitionServicesProvider.future);
      return services.audit.list(pluginId: pluginId);
    });

/// The "Acquisition history" section of the plugin detail screen: one
/// sentence per record, newest first, capped at
/// [AcquisitionHistoryLimits.maxListedRecords]. The section is hidden while
/// loading, when the history is empty, and when it cannot be read: a plugin
/// that never acquired anything shows nothing here.
class PluginAcquisitionHistory extends ConsumerWidget {
  const PluginAcquisitionHistory({super.key, required this.pluginId});

  final String pluginId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(pluginAcquisitionHistoryProvider(pluginId));
    // Newest first, whatever order the source gives.
    final all = [...?records.value]
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    if (all.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final now = ref.watch(pluginDetailNowProvider)();
    final shown = all.take(AcquisitionHistoryLimits.maxListedRecords).toList();

    return Column(
      key: acquisitionHistoryKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: GolpoSpacing.xxl,
            bottom: GolpoSpacing.md,
          ),
          child: Semantics(
            header: true,
            child: Text(acquisitionHeading, style: theme.textTheme.titleMedium),
          ),
        ),
        for (final a in shown)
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
        if (all.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.xs),
            child: Text(
              acquisitionMoreText(shown.length, all.length),
              key: acquisitionHistoryMoreKey,
              style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
            ),
          ),
      ],
    );
  }
}

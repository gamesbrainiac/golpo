import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_report_address.dart';
import 'package:golpo/platform/external_links/external_link_providers.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const detailReportKey = ValueKey('plugin-detail-report');
const detailReportFailedKey = ValueKey('plugin-detail-report-failed');
const detailReportPageKey = ValueKey('plugin-detail-report-page');

/// "Report a problem with this plugin" (open-store-plugins design D15). It is
/// given the plugin's name and version only, shows the address it made and
/// opens it in the system browser when the user agrees. The app itself sends
/// nothing.
class PluginReportSection extends ConsumerStatefulWidget {
  const PluginReportSection({
    super.key,
    required this.name,
    required this.version,
  });

  final String name;
  final String? version;

  @override
  ConsumerState<PluginReportSection> createState() =>
      _PluginReportSectionState();
}

class _PluginReportSectionState extends ConsumerState<PluginReportSection>
    with AutomaticKeepAliveClientMixin {
  final _failedBox = GlobalKey();
  var _failed = false;

  /// The message stays when the user scrolls away and back.
  @override
  bool get wantKeepAlive => _failed;

  void _setFailed(bool failed) {
    if (!mounted || _failed == failed) return;
    setState(() => _failed = failed);
    updateKeepAlive();
  }

  Future<void> _report() async {
    _setFailed(false);
    await confirmExternalLink(
      context,
      pluginReportAddress(
        name: widget.name,
        version: widget.version,
      ).toString(),
      ref.read(externalLinkLauncherProvider),
      explanation: reportSheetText,
      onNotOpened: _showFailed,
    );
  }

  void _showFailed() {
    _setFailed(true);
    // The message is below the button and may be off the screen: bring its
    // title to the top.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _failedBox.currentContext;
      if (box == null || !box.mounted) return;
      unawaited(Scrollable.ensureVisible(box));
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    void report() => unawaited(_report());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          container: true,
          label: reportSpoken,
          excludeSemantics: true,
          onTap: report,
          child: OutlinedButton.icon(
            key: detailReportKey,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              // Room above and below a label that wraps at large text sizes.
              padding: const EdgeInsets.symmetric(
                horizontal: GolpoSpacing.xl,
                vertical: GolpoSpacing.md,
              ),
            ),
            onPressed: report,
            icon: const Icon(Icons.flag_outlined),
            label: const Text(reportLabel),
          ),
        ),
        const SizedBox(height: GolpoSpacing.md),
        Text(
          reportHint,
          style: theme.textTheme.bodySmall?.copyWith(color: palette.muted),
        ),
        if (_failed)
          Padding(
            key: _failedBox,
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Column(
              key: detailReportFailedKey,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reportFailedTitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: palette.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: GolpoSpacing.xs),
                      Text(reportFailedText, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(height: GolpoSpacing.xs),
                SelectableText(
                  pluginReportPage,
                  key: detailReportPageKey,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/overview/settings_state.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings tab: one row per section with its icon, its name and how it is
/// set, in groups (settings-overview design D1 to D3). A tap opens the page of
/// the section; explanations and controls are only there.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => PlaceholderScreen(
    title: 'Settings',
    children: [
      Expanded(
        child: CoveredScrollView.box(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final group in SettingsGroup.values) _Group(group)],
          ),
        ),
      ),
    ],
  );
}

/// The heading of a group and its rows on one card; nothing when it has none.
class _Group extends ConsumerWidget {
  const _Group(this.group);

  final SettingsGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sections = [
      for (final section in group.sections)
        if (ref.watch(settingsSectionShownProvider(section))) section,
    ];
    if (sections.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            GolpoSpacing.xs,
            GolpoSpacing.xxl,
            GolpoSpacing.xs,
            GolpoSpacing.sm,
          ),
          child: Semantics(
            container: true,
            header: true,
            child: Text(
              group.title,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        // A Material and not a box: the touch ripples are painted on it.
        Material(
          color: palette.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GolpoRadii.card),
            side: BorderSide(color: palette.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, section) in sections.indexed) ...[
                if (index > 0)
                  Divider(
                    color: palette.outline,
                    indent: GolpoSpacing.lg,
                    endIndent: GolpoSpacing.lg,
                  ),
                _Row(section),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends ConsumerWidget {
  _Row(this.section) : super(key: section.rowKey);

  /// At least 56 (design D3); it grows with the text.
  static const double _minHeight = 58;
  static const double _iconGround = 38;

  final SettingsSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(settingsStateProvider(section));
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    void open() => unawaited(context.push(section.location));
    return Semantics(
      button: true,
      container: true,
      label: state == null ? section.title : '${section.title}, ${state.text}',
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GolpoSpacing.lg,
              vertical: GolpoSpacing.sm,
            ),
            child: Row(
              children: [
                Container(
                  width: _iconGround,
                  height: _iconGround,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(section.icon, size: 23, color: palette.accent),
                ),
                const SizedBox(width: GolpoSpacing.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        section.title,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                      if (state != null)
                        Text(
                          state.text,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: state.isProblem ? palette.danger : null,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: GolpoSpacing.md),
                Icon(Icons.chevron_right, color: palette.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

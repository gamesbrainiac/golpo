import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/settings/overview/settings_panes.dart';
import 'package:golpo/features/settings/overview/settings_sections.dart';
import 'package:golpo/features/settings/overview/settings_state.dart';
import 'package:golpo/shell/placeholder_screen.dart';
import 'package:golpo/shell/shell_layout.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// The Settings tab: one row per section with its icon, its name and how it is
/// set, in groups (settings-overview design D1 to D3). A tap opens the page of
/// the section; explanations and controls are only there.
///
/// On a wide window it stands beside the page that is [open]
/// (`SettingsPanes`), and that row is marked.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({this.open, super.key});

  /// The section whose page is open beside it; null when it stands alone.
  final SettingsSection? open;

  @override
  Widget build(BuildContext context) => PlaceholderScreen(
    title: 'Settings',
    children: [
      Expanded(
        child: SettingsPlace(
          child: CoveredScrollView.box(
            key: const PageStorageKey('settings-overview'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final group in SettingsGroup.values) _Group(group, open),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// The heading of a group and its rows on one card; nothing when it has none.
class _Group extends ConsumerWidget {
  const _Group(this.group, this.open);

  final SettingsGroup group;
  final SettingsSection? open;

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
                _Row(section, open == null ? null : open == section),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Row extends ConsumerStatefulWidget {
  _Row(this.section, this.isOpen) : super(key: section.rowKey);

  /// At least 56 (design D3); it grows with the text.
  static const double _minHeight = 58;
  static const double _iconGround = 38;

  final SettingsSection section;

  /// Whether its page is the one beside the overview; null without one.
  final bool? isOpen;

  @override
  ConsumerState<_Row> createState() => _RowState();
}

class _RowState extends ConsumerState<_Row> {
  @override
  void initState() {
    super.initState();
    if (widget.isOpen ?? false) _show();
  }

  @override
  void didUpdateWidget(_Row old) {
    super.didUpdateWidget(old);
    if ((widget.isOpen ?? false) && !(old.isOpen ?? false)) _show();
  }

  /// Scrolls the list when a link opened a page whose row is out of sight.
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) context.findRenderObject()?.showOnScreen();
  });

  @override
  Widget build(BuildContext context) {
    final section = widget.section;
    final isOpen = widget.isOpen ?? false;
    final state = ref.watch(settingsStateProvider(section));
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    // Less room around the text, so that the longest name fits in one line on
    // a phone 320 wide at 200 percent.
    final isLarge =
        ShellLayout.textGrowthOf(MediaQuery.textScalerOf(context)) > 1.5;
    void open() => openSectionFromRow(context, section);
    return Semantics(
      button: true,
      container: true,
      selected: widget.isOpen,
      label: state == null ? section.title : '${section.title}, ${state.text}',
      excludeSemantics: true,
      onTap: open,
      child: Stack(
        children: [
          Ink(
            color: isOpen ? palette.raised : null,
            child: InkWell(
              onTap: open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _Row._minHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isLarge ? GolpoSpacing.sm : GolpoSpacing.lg,
                    vertical: GolpoSpacing.sm,
                  ),
                  child: _content(theme, palette, state, isLarge: isLarge),
                ),
              ),
            ),
          ),
          // Says it without colour, as the bar of the navigation rail.
          if (isOpen)
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: 3,
              child: ColoredBox(color: palette.accent),
            ),
        ],
      ),
    );
  }

  Widget _content(
    ThemeData theme,
    GolpoPalette palette,
    SettingsState? state, {
    required bool isLarge,
  }) => Row(
    children: [
      Container(
        width: _Row._iconGround,
        height: _Row._iconGround,
        decoration: BoxDecoration(
          color: palette.accent.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Icon(widget.section.icon, size: 23, color: palette.accent),
      ),
      SizedBox(width: isLarge ? GolpoSpacing.sm : GolpoSpacing.lg),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.section.title,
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
      SizedBox(width: isLarge ? GolpoSpacing.xxs : GolpoSpacing.md),
      Icon(Icons.chevron_right, color: palette.muted),
    ],
  );
}

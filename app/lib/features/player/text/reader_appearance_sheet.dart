import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/reader_appearance_providers.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

// The reader's appearance controls (add-companion-texts task 2.12): font size
// stepper, typeface, line spacing, margins and Reset. The reader screen (task
// 2.14) opens it with [showReaderAppearanceSheet] and hosts the live reader
// behind it; every change is saved at once and the reader, which watches
// readerAppearanceProvider, reflows.

/// Key of the "Smaller text" button.
const readerFontDecreaseKey = ValueKey('reader-font-decrease');

/// Key of the "Larger text" button.
const readerFontIncreaseKey = ValueKey('reader-font-increase');

/// Key of the current font size text.
const readerFontValueKey = ValueKey('reader-font-value');

/// Key of the Reset button.
const readerAppearanceResetKey = ValueKey('reader-appearance-reset');

/// Key of the typeface choice for [typeface].
ValueKey<String> readerTypefaceKey(ReaderTypeface typeface) =>
    ValueKey('reader-typeface-${typeface.name}');

/// Key of the line spacing choice for [spacing].
ValueKey<String> readerSpacingKey(ReaderLineSpacing spacing) =>
    ValueKey('reader-spacing-${spacing.name}');

/// Key of the margin choice for [margin].
ValueKey<String> readerMarginKey(ReaderMargin margin) =>
    ValueKey('reader-margin-${margin.name}');

/// Smallest comfortable touch target.
const double _minTarget = 44;

/// Opens the appearance controls as a modal bottom sheet.
Future<void> showReaderAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => const ReaderAppearanceSheet(),
  );
}

/// The content of the appearance sheet.
class ReaderAppearanceSheet extends ConsumerStatefulWidget {
  const ReaderAppearanceSheet({super.key});

  @override
  ConsumerState<ReaderAppearanceSheet> createState() =>
      _ReaderAppearanceSheetState();
}

class _ReaderAppearanceSheetState extends ConsumerState<ReaderAppearanceSheet> {
  /// The value just chosen, shown until the store reports it, so quick taps
  /// build on each other.
  ReaderAppearance? _pending;

  Future<void> _apply(ReaderAppearance next, String announcement) async {
    setState(() => _pending = next);
    announcerFor(context)(announcement);
    final settings = await ref.read(readerAppearanceSettingsProvider.future);
    await settings.save(next);
  }

  Future<void> _reset() async {
    setState(() => _pending = const ReaderAppearance());
    announcerFor(context)('Reader appearance reset to defaults');
    final settings = await ref.read(readerAppearanceSettingsProvider.future);
    await settings.reset();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    ref.listen(readerAppearanceProvider, (_, next) {
      if (next.value == _pending) setState(() => _pending = null);
    });
    final appearance =
        _pending ??
        ref.watch(readerAppearanceProvider).value ??
        const ReaderAppearance();
    final styles = ReaderTextStyles.resolve(appearance, palette);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        GolpoSpacing.screenPadding,
        0,
        GolpoSpacing.screenPadding,
        GolpoSpacing.screenPadding,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('Reader appearance', style: theme.textTheme.titleLarge),
          ),
          const SizedBox(height: GolpoSpacing.lg),
          _Group(
            title: 'Font size',
            value: '${appearance.fontPercent} percent',
            child: Row(
              children: [
                _StepButton(
                  buttonKey: readerFontDecreaseKey,
                  icon: Icons.remove,
                  label: 'Smaller text',
                  onTap: appearance.canDecrease
                      ? () => unawaited(
                          _step(appearance, appearance.fontStep - 1),
                        )
                      : null,
                ),
                Expanded(
                  // The group's label already says the value.
                  child: ExcludeSemantics(
                    child: Text(
                      '${appearance.fontPercent}%',
                      key: readerFontValueKey,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                _StepButton(
                  buttonKey: readerFontIncreaseKey,
                  icon: Icons.add,
                  label: 'Larger text',
                  onTap: appearance.canIncrease
                      ? () => unawaited(
                          _step(appearance, appearance.fontStep + 1),
                        )
                      : null,
                ),
              ],
            ),
          ),
          _Group(
            title: 'Typeface',
            value: appearance.typeface.label,
            child: _Choices<ReaderTypeface>(
              values: ReaderTypeface.values,
              selected: appearance.typeface,
              label: (v) => v.label,
              choiceKey: readerTypefaceKey,
              onPick: (v) => unawaited(
                _apply(appearance.copyWith(typeface: v), 'Typeface ${v.label}'),
              ),
            ),
          ),
          _Group(
            title: 'Line spacing',
            value: appearance.lineSpacing.label,
            child: _Choices<ReaderLineSpacing>(
              values: ReaderLineSpacing.values,
              selected: appearance.lineSpacing,
              label: (v) => v.label,
              choiceKey: readerSpacingKey,
              onPick: (v) => unawaited(
                _apply(
                  appearance.copyWith(lineSpacing: v),
                  'Line spacing ${v.label}',
                ),
              ),
            ),
          ),
          _Group(
            title: 'Margins',
            value: appearance.margin.label,
            child: _Choices<ReaderMargin>(
              values: ReaderMargin.values,
              selected: appearance.margin,
              label: (v) => v.label,
              choiceKey: readerMarginKey,
              onPick: (v) => unawaited(
                _apply(appearance.copyWith(margin: v), 'Margins ${v.label}'),
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: styles.horizontalMargin,
              vertical: GolpoSpacing.md,
            ),
            decoration: BoxDecoration(
              color: styles.background,
              border: Border.all(color: palette.outline),
              borderRadius: BorderRadius.circular(GolpoRadii.md),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chapter one', style: styles.heading(2)),
                SizedBox(height: styles.paragraphSpacing),
                Text(
                  'The quick brown fox jumps over the lazy dog.',
                  style: styles.body,
                ),
              ],
            ),
          ),
          const SizedBox(height: GolpoSpacing.lg),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minTarget),
            child: OutlinedButton(
              key: readerAppearanceResetKey,
              onPressed: () => unawaited(_reset()),
              child: const Text('Reset to defaults'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _step(ReaderAppearance current, int step) => _apply(
    current.copyWith(fontStep: step),
    'Font size ${ReaderAppearance.fontPercents[step.clamp(0, ReaderAppearance.maxFontStep)]} percent',
  );
}

/// A titled control group whose label carries its current value.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.value, required this.child});

  final String title;
  final String value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: GolpoSpacing.lg),
      child: Semantics(
        container: true,
        label: '$title, $value',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Text(title, style: theme.textTheme.labelLarge),
            ),
            const SizedBox(height: GolpoSpacing.sm),
            child,
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton.outlined(
      key: buttonKey,
      tooltip: label,
      constraints: const BoxConstraints(
        minWidth: _minTarget,
        minHeight: _minTarget,
      ),
      onPressed: onTap,
      icon: Icon(icon),
    );
  }
}

class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.values,
    required this.selected,
    required this.label,
    required this.choiceKey,
    required this.onPick,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final Key Function(T) choiceKey;
  final void Function(T) onPick;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Wrap(
      spacing: GolpoSpacing.md,
      runSpacing: GolpoSpacing.md,
      children: [
        for (final v in values)
          Semantics(
            button: true,
            selected: v == selected,
            label: label(v),
            excludeSemantics: true,
            onTap: () => onPick(v),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: _minTarget,
                minWidth: _minTarget,
              ),
              child: Material(
                color: v == selected ? palette.accent : palette.raised,
                borderRadius: BorderRadius.circular(GolpoRadii.md),
                child: InkWell(
                  key: choiceKey(v),
                  borderRadius: BorderRadius.circular(GolpoRadii.md),
                  onTap: () => onPick(v),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GolpoSpacing.lg,
                      vertical: GolpoSpacing.md,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: Text(
                        label(v),
                        style: TextStyle(
                          color: v == selected
                              ? palette.onAccent
                              : palette.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

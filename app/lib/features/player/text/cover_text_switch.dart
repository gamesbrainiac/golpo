/// The Cover / Text switch of the player header and the slot that shows the
/// reader in the cover area (add-companion-texts task 2.15).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the switch and its segments, for tests.
const playerTabSwitchKey = ValueKey('player-tab-switch');
const playerTabCoverKey = ValueKey('player-tab-cover');
const playerTabTextKey = ValueKey('player-tab-text');

/// Key of the slot that holds the cover and the reader.
const playerTextSlotKey = ValueKey('player-text-slot');

/// How long the reader fades in (and the titles out) when the tab changes.
const Duration playerTabFade = Duration(milliseconds: 150);

/// The size the hidden reader is laid out at under Cover.
const double _offstageMin = 320;

/// What a screen reader says once when the tab changes.
String tabAnnouncement(PlayerTab tab) =>
    tab == PlayerTab.text ? 'Showing the text' : 'Showing the cover';

/// The two-segment control: "Cover" and "Text". A labelled group; each
/// segment is at least 44 points, focusable (Enter and Space choose it) and
/// says "Text, selected" when it is the chosen one.
class PlayerTabSwitch extends StatelessWidget {
  const PlayerTabSwitch({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final PlayerTab selected;
  final ValueChanged<PlayerTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      container: true,
      label: 'Cover or text',
      child: DecoratedBox(
        key: playerTabSwitchKey,
        decoration: ShapeDecoration(
          color: palette.raised,
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Segment(
              key: playerTabCoverKey,
              label: 'Cover',
              selected: selected == PlayerTab.cover,
              onTap: () => onSelect(PlayerTab.cover),
            ),
            _Segment(
              key: playerTabTextKey,
              label: 'Text',
              selected: selected == PlayerTab.text,
              onTap: () => onSelect(PlayerTab.text),
            ),
          ],
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: selected ? '$label, selected' : label,
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.accent : const Color(0x00000000),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected ? palette.onAccent : palette.text,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cover area: holds the [cover] and, once Text was chosen, the reader of
/// [bookId]. Both stay mounted while the other shows (offstage, no ticks, no
/// focus), so the reader keeps its scroll position and the cover its state.
///
/// Gives both the whole bounded area; nothing here listens to drags, so the
/// text owns every vertical drag inside it.
class PlayerCoverTextSlot extends ConsumerStatefulWidget {
  const PlayerCoverTextSlot({
    super.key,
    required this.bookId,
    required this.showText,
    required this.cover,
    this.hiddenReaderWidth,
  });

  final String bookId;
  final bool showText;
  final Widget cover;

  /// In portrait: the width the reader will have under Text. While Cover
  /// shows, the hidden reader is laid out that wide (and at least
  /// [_offstageMin] high), so choosing Text does not change its width and
  /// the text does not re-wrap or move.
  final double? hiddenReaderWidth;

  @override
  ConsumerState<PlayerCoverTextSlot> createState() => _SlotState();
}

class _SlotState extends ConsumerState<PlayerCoverTextSlot> {
  String? _builtFor;

  @override
  Widget build(BuildContext context) {
    if (_builtFor != widget.bookId) _builtFor = null;
    if (widget.showText) _builtFor = widget.bookId;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final reader = _builtFor == null
        ? null
        : TickerMode(
            enabled: widget.showText,
            child: ExcludeFocus(
              excluding: !widget.showText,
              child: TweenAnimationBuilder<double>(
                // Fades in when Text is chosen; hides at once; no fade with
                // the system's reduced motion.
                tween: Tween(begin: 0, end: widget.showText ? 1 : 0),
                duration: widget.showText && !reduceMotion
                    ? playerTabFade
                    : Duration.zero,
                builder: (context, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
                child: ReaderScreenBody(
                  key: ValueKey('player-reader-${widget.bookId}'),
                  bookId: widget.bookId,
                  textShown: widget.showText,
                ),
              ),
            ),
          );
    return Stack(
      key: playerTextSlotKey,
      fit: StackFit.expand,
      children: [
        Offstage(offstage: widget.showText, child: widget.cover),
        if (reader != null)
          Offstage(
            offstage: !widget.showText,
            // Under Cover the slot is the cover's square, too small for the
            // reader's chrome; the hidden reader is laid out at this size
            // instead (it is never seen). Under Text the constraints pass.
            child: LayoutBuilder(
              builder: (context, box) {
                double hiddenWidth(BoxConstraints b) =>
                    widget.hiddenReaderWidth ?? b.maxWidth;
                double hiddenHeight(BoxConstraints b) =>
                    widget.hiddenReaderWidth == null
                    ? b.maxHeight
                    : _offstageMin;
                return OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: widget.showText ? box.maxWidth : hiddenWidth(box),
                  maxWidth: widget.showText ? box.maxWidth : hiddenWidth(box),
                  minHeight: widget.showText
                      ? box.maxHeight
                      : hiddenHeight(box),
                  maxHeight: widget.showText
                      ? box.maxHeight
                      : hiddenHeight(box),
                  child: reader,
                );
              },
            ),
          ),
      ],
    );
  }
}

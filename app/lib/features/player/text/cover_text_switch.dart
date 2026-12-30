/// The Cover / Text / Recap switch of the player header and the slot that shows
/// the reader or the recap in the cover area (add-companion-texts task 2.15,
/// add-book-summaries task 3.5).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/recap/recap_tab.dart';
import 'package:golpo/features/player/text/chrome/reader_screen_body.dart';
import 'package:golpo/features/player/text/companion_link_watcher.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the switch and its segments, for tests.
const playerTabSwitchKey = ValueKey('player-tab-switch');
const playerTabCoverKey = ValueKey('player-tab-cover');
const playerTabTextKey = ValueKey('player-tab-text');
const playerTabRecapKey = ValueKey('player-tab-recap');

/// Room at each side of a label, and where three segments have little room.
const double playerTabPadding = 16;
const double playerTabTightPadding = 8;

/// Key of the slot that holds the cover and the reader.
const playerTextSlotKey = ValueKey('player-text-slot');

/// How long the reader or the recap fades in when it is chosen.
const Duration playerTabFade = Duration(milliseconds: 150);

/// The size the hidden reader is laid out at under Cover.
const double _offstageMin = 320;

/// What a screen reader says once when the tab changes.
String tabAnnouncement(PlayerTab tab) => switch (tab) {
  PlayerTab.cover => 'Showing the cover',
  PlayerTab.text => 'Showing the text',
  PlayerTab.recap => 'Showing the recap',
};

/// The words on the segment of [tab].
String playerTabLabel(PlayerTab tab) => switch (tab) {
  PlayerTab.cover => 'Cover',
  PlayerTab.text => 'Text',
  PlayerTab.recap => 'Recap',
};

/// The segmented control: "Cover", "Text" and "Recap", those of [tabs]. A
/// labelled group; each segment is at least 44 points, focusable (Enter and
/// Space choose it) and says "Text, selected" when it is the chosen one.
class PlayerTabSwitch extends StatelessWidget {
  const PlayerTabSwitch({
    super.key,
    required this.selected,
    required this.onSelect,
    this.tabs = const [PlayerTab.cover, PlayerTab.text],
    this.sidePadding = playerTabPadding,
    this.fillsWidth = false,
  });

  /// Whether the segments share the whole width and a label too large for its
  /// share is drawn smaller. The segments keep their height.
  final bool fillsWidth;

  /// The segments, in order.
  final List<PlayerTab> tabs;

  /// Room at each side of a label.
  final double sidePadding;

  final PlayerTab selected;
  final ValueChanged<PlayerTab> onSelect;

  Widget _share(Widget segment) =>
      fillsWidth ? Expanded(child: segment) : segment;

  @override
  Widget build(BuildContext context) {
    final palette =
        Theme.of(context).extension<GolpoPalette>() ?? GolpoPalette.dark;
    return Semantics(
      container: true,
      label: switch (tabs) {
        [PlayerTab.cover, PlayerTab.text] => 'Cover or text',
        [PlayerTab.cover, PlayerTab.recap] => 'Cover or recap',
        _ => 'Cover, text or recap',
      },
      child: DecoratedBox(
        key: playerTabSwitchKey,
        decoration: ShapeDecoration(
          color: palette.raised,
          shape: const StadiumBorder(),
        ),
        child: Row(
          mainAxisSize: fillsWidth ? MainAxisSize.max : MainAxisSize.min,
          children: [
            for (final tab in tabs)
              _share(
                _Segment(
                  key: switch (tab) {
                    PlayerTab.cover => playerTabCoverKey,
                    PlayerTab.text => playerTabTextKey,
                    PlayerTab.recap => playerTabRecapKey,
                  },
                  label: playerTabLabel(tab),
                  sidePadding: sidePadding,
                  selected: selected == tab,
                  onTap: () => onSelect(tab),
                ),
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
    required this.sidePadding,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double sidePadding;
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
              padding: EdgeInsets.symmetric(horizontal: sidePadding),
              child: Center(
                widthFactor: 1,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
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
      ),
    );
  }
}

/// The cover area: holds the [cover] and, once chosen, the reader and the recap
/// of [bookId]. All stay mounted while another shows (offstage, no ticks, no
/// focus), so the reader keeps its scroll position, the recap its open summary
/// and the cover its state.
///
/// Gives both the whole bounded area; nothing here listens to drags, so the
/// text owns every vertical drag inside it.
class PlayerCoverTextSlot extends ConsumerStatefulWidget {
  const PlayerCoverTextSlot({
    super.key,
    required this.bookId,
    required this.showText,
    required this.cover,
    required this.hiddenReaderWidth,
    this.showRecap = false,
  });

  final String bookId;
  final bool showText;
  final bool showRecap;
  final Widget cover;

  /// The width the reader will have under Text. While Cover shows, the hidden
  /// reader is laid out that wide (and [_offstageMin] high), so choosing Text
  /// does not change its width and the text does not re-wrap or move.
  final double hiddenReaderWidth;

  @override
  ConsumerState<PlayerCoverTextSlot> createState() => _SlotState();
}

class _SlotState extends ConsumerState<PlayerCoverTextSlot> {
  String? _readerFor;
  String? _recapFor;

  @override
  Widget build(BuildContext context) {
    final bookId = widget.bookId;
    if (_readerFor != bookId) _readerFor = null;
    if (_recapFor != bookId) _recapFor = null;
    if (widget.showText) _readerFor = bookId;
    if (widget.showRecap) _recapFor = bookId;
    return Stack(
      key: playerTextSlotKey,
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: widget.showText || widget.showRecap,
          child: widget.cover,
        ),
        if (_readerFor != null)
          _pane(
            const ValueKey('player-reader-pane'),
            shown: widget.showText,
            child: ReaderScreenBody(
              key: ValueKey('player-reader-$bookId'),
              bookId: bookId,
              textShown: widget.showText,
            ),
          ),
        if (_recapFor != null)
          _pane(
            const ValueKey('player-recap-pane'),
            shown: widget.showRecap,
            child: RecapTab(
              key: ValueKey('player-recap-$bookId'),
              bookId: bookId,
              shown: widget.showRecap,
            ),
          ),
      ],
    );
  }

  /// [child] over the whole slot; hidden and at rest unless [shown].
  Widget _pane(Key key, {required bool shown, required Widget child}) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final pane = TickerMode(
      enabled: shown,
      child: ExcludeFocus(
        excluding: !shown,
        child: TweenAnimationBuilder<double>(
          // Fades in when it is chosen; hides at once; no fade with the
          // system's reduced motion.
          tween: Tween(begin: 0, end: shown ? 1 : 0),
          duration: shown && !reduceMotion ? playerTabFade : Duration.zero,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: child,
        ),
      ),
    );
    return Offstage(
      key: key,
      offstage: !shown,
      // Under Cover the slot is the cover's square, too small for the reader's
      // chrome; a hidden pane is laid out at this size instead (it is never
      // seen). A shown one gets the constraints of the slot.
      child: LayoutBuilder(
        builder: (context, box) => OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: shown ? box.maxWidth : widget.hiddenReaderWidth,
          maxWidth: shown ? box.maxWidth : widget.hiddenReaderWidth,
          minHeight: shown ? box.maxHeight : _offstageMin,
          maxHeight: shown ? box.maxHeight : _offstageMin,
          child: pane,
        ),
      ),
    );
  }
}

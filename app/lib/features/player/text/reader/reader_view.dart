import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo/features/player/text/reader/external_link_sheet.dart';
import 'package:golpo/features/player/text/reader/paragraph_actions.dart';
import 'package:golpo/features/player/text/reader/reader_blocks.dart';
import 'package:golpo/features/player/text/reader/reader_column.dart';
import 'package:golpo/features/player/text/reader/reader_highlight.dart';
import 'package:golpo/features/player/text/reader/reader_layout.dart';
import 'package:golpo/features/player/text/reader/reader_limits.dart';
import 'package:golpo/features/player/text/reader/reader_marker.dart';
import 'package:golpo/features/player/text/reader/reader_placement.dart';
import 'package:golpo/features/player/text/reader/reader_source.dart';
import 'package:golpo/features/player/text/reader_text_styles.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

export 'package:golpo/features/player/text/reader/paragraph_actions.dart'
    show readerHearingThisKey, readerListenFromHereKey;

// The reader widget (add-companion-texts task 2.13, design D7): a scroll view
// of blocks in which at most two chapters are in memory.
//
// How it stays put. The whole text is ONE list of blocks, numbered across
// chapters from the manifest's block counts, split in two slivers at a
// "landing" block: the landing block and everything after it in the sliver
// that is the scroll view's centre, everything before it in a sliver that
// grows upwards from it. Blocks of a chapter that is not in memory are blank
// placeholders of an estimated height. Loading or dropping a chapter that is
// above the viewport therefore never moves what is on screen, and a jump
// (a link, a restored position, a font-size change) is made by choosing a new
// landing block, so the target sits exactly at the top.

// Something may lie over the lower part of the text: the player's controls in
// portrait (task 2.33). The bottom padding of the MediaQuery says how much. The
// view goes on under it, but only the part above it is "the page": that is
// what every place is put on and measured against, and the last block ends
// above it.

/// Keys whose press scrolls the text (paging, arrows, Home, End, Space).
final Set<LogicalKeyboardKey> _scrollKeys = {
  LogicalKeyboardKey.pageUp,
  LogicalKeyboardKey.pageDown,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.home,
  LogicalKeyboardKey.end,
  LogicalKeyboardKey.space,
};

/// Key of the Back control shown after an internal link was followed.
const readerBackKey = ValueKey('reader-back');

/// Key of a chapter's retry row.
const readerChapterRetryKey = ValueKey('reader-chapter-retry');

/// Key of the empty gutter strip of the top-level block at [globalIndex].
ValueKey<String> readerGutterKey(int globalIndex) =>
    ValueKey('reader-gutter-$globalIndex');

/// Key of the row of the top-level block at [globalIndex].
ValueKey<String> readerBlockKey(int globalIndex) =>
    ValueKey('reader-block-$globalIndex');

/// Drives a [ReaderView] from outside (the chrome's contents list, follow
/// mode) and tells what it is showing.
class ReaderController extends ChangeNotifier implements ReaderPlacer {
  _ReaderViewState? _state;

  /// The estimated place (null: none). Listened to by the label of each row,
  /// so moving it never rebuilds the text.
  final ValueNotifier<ReaderMarker?> markerListenable =
      ValueNotifier<ReaderMarker?>(null);

  /// The marked text (null: none). Listened to by the painter behind each
  /// paragraph, so that marking never rebuilds the text or lays it out.
  final ValueNotifier<ReaderHighlight?> highlightListenable =
      ValueNotifier<ReaderHighlight?>(null);

  @override
  void dispose() {
    markerListenable.dispose();
    highlightListenable.dispose();
    super.dispose();
  }

  /// Whether the internal Back stack has an entry.
  bool get canGoBack => _state?._back.isNotEmpty ?? false;

  /// The chapter at the top of the view, or null before the first layout.
  int? get currentChapter => _state?._currentChapter;

  /// Whether the text is laid out and showing content (a jump can land).
  @override
  bool get isReady {
    final s = _state;
    return s != null && s._ready && !s._empty && !s._bootFailed;
  }

  /// Chapters whose blocks are in memory now (never more than two).
  Set<int> get residentChapters => {...?_state?._loaded.keys};

  /// The place at the top of the view (a line of the top block), or null
  /// before the first layout.
  TextLocation? get location => _state?._currentLocation();

  /// Jumps to [target]; the place being left is NOT pushed on the Back stack
  /// (a contents entry or follow move is not an internal link).
  Future<void> jumpTo(TextLocation target) =>
      _state?._jump(target, pushBack: false) ?? Future.value();

  /// Follows an internal link: like [jumpTo] but the place left goes on the
  /// Back stack.
  Future<void> followLink(InternalLinkTarget target) =>
      _state?._followInternal(target) ?? Future.value();

  /// Returns to the place before the last followed link, if any.
  Future<void> goBack() => _state?._goBack() ?? Future.value();

  @override
  void setMarker(ReaderMarker? marker) {
    if (markerListenable.value != marker) markerListenable.value = marker;
  }

  @override
  ViewportFacts viewportFacts(int chapter, int block, double fraction) =>
      _state?._factsOf(chapter, block, fraction) ??
      const ViewportFacts.notLaidOut();

  @override
  Future<ReaderPlacement> placeAt({
    required int chapter,
    required int block,
    required double fraction,
    required double anchor,
    required bool animated,
    Duration duration = Duration.zero,
  }) =>
      _state?._placeAt(
        chapter: chapter,
        block: block,
        fraction: fraction,
        anchor: anchor,
        animated: animated,
        duration: duration,
      ) ??
      Future.value(ReaderPlacement.unavailable);

  /// Marks the text of [target] for [readerHighlightTime], in place of what is
  /// marked now. False, marking nothing, while that text is not laid out on or
  /// near the page. A line that is just outside the page is brought into it.
  bool highlight(ReaderHighlightTarget target) =>
      _state?._highlight(target) ?? false;

  /// Ends the mark now; without [fade] in this very frame.
  void clearHighlight({bool fade = true}) => _state?._endHighlight(fade: fade);

  void _changed() => notifyListeners();
}

/// The reader. Appearance is a plain parameter: the chrome watches
/// `readerAppearanceProvider` and passes it down.
class ReaderView extends StatefulWidget {
  const ReaderView({
    super.key,
    required this.source,
    required this.appearance,
    required this.launcher,
    this.initialLocation = TextLocation.start,
    this.controller,
    this.onLocationChanged,
    this.onChapterChanged,
    this.onUserScroll,
    this.onUserNavigated,
    this.onHearingThis,
    this.onListenFromHere,
    this.onClearCorrections,
    this.paragraphOffer,
  });

  final ReaderTextSource source;
  final ReaderAppearance appearance;

  /// Opens an address after the user confirmed it.
  final ExternalLinkLauncher launcher;

  /// Where to open; fitted to the manifest and the chapter.
  final TextLocation initialLocation;
  final ReaderController? controller;

  /// The top of the view, debounced; save it with the position saver.
  final ValueChanged<TextLocation>? onLocationChanged;

  /// The chapter at the top of the view changed.
  final ValueChanged<int>? onChapterChanged;

  /// The user moved the text by hand (finger drag or fling, mouse wheel,
  /// trackpad, keyboard paging, a scrollbar drag); with the chapter at the
  /// top, if known. Never called for `jumpTo`, restoring on open, a relayout
  /// after an appearance change or a chapter loading above the view.
  final ValueChanged<int?>? onUserScroll;

  /// The user followed an internal link into this chapter.
  final ValueChanged<int>? onUserNavigated;

  /// "I'm hearing this" on a tapped paragraph, with the tapped place.
  final ValueChanged<TextLocation>? onHearingThis;

  /// "Listen from about here" on a tapped paragraph, with the tapped place.
  final ValueChanged<TextLocation>? onListenFromHere;

  /// A clear action was chosen on the paragraph sheet.
  final void Function(ParagraphChoice choice, TextLocation place)?
  onClearCorrections;

  /// What the paragraph sheet offers for a tapped place; both actions are
  /// enabled when absent.
  final ParagraphOfferOf? paragraphOffer;

  @override
  State<ReaderView> createState() => _ReaderViewState();
}

/// A chapter in memory with what the rows need to know about it.
final class _Resident {
  _Resident(this.chapter) {
    var n = 0;
    final ordinals = <int, int>{};
    for (var i = 0; i < chapter.blocks.length; i++) {
      if (chapter.blocks[i] is TextImageBlock) ordinals[i] = ++n;
    }
    imageOrdinals = ordinals;
    imageCount = n;
  }

  final TextChapter chapter;
  late final Map<int, int> imageOrdinals;
  late final int imageCount;
}

class _ReaderViewState extends State<ReaderView>
    with SingleTickerProviderStateMixin {
  late List<int> _starts;
  final Map<int, _Resident> _loaded = {};
  final Set<int> _loading = {};
  final Set<int> _failed = {};
  Set<int> _wanted = {};

  final ScrollController _scroll = ScrollController(keepScrollOffset: false);
  final GlobalKey _viewportKey = GlobalKey();
  final Key _centerKey = UniqueKey();
  final Map<int, _RegionState> _registry = {};
  final List<TextLocation> _back = [];

  bool _ready = false;
  bool _empty = false;
  bool _bootFailed = false;
  int _generation = 0;

  /// The global index of the centre block, and the character of it that
  /// should be at the top once laid out.
  int _landing = 0;
  int _intraChar = 0;

  /// When set, the landing puts this fraction of the landing block at this
  /// fraction of the viewport (an automatic scroll to a block that was not
  /// built), instead of the block's top at the top of the view.
  ({double fraction, double anchor})? _landPlace;

  /// Counts the landings; the corrections after layout belong to one of them,
  /// and those of a landing that another replaced stop. Two of them in one
  /// frame would both correct the same layout and land beside the place.
  int _landingRun = 0;

  /// Whether the newest landing is not corrected yet: the rows measured now
  /// may still be those of the layout before it.
  bool _landingOpen = false;

  /// Counts the times the user took the text over, so an automatic scroll
  /// can tell it was interrupted.
  int _userEpoch = 0;

  /// How much of the lower part of the view is covered, as of the last build.
  double _covered = 0;

  /// The height of the page: the part of [viewport] that is not covered.
  double _pageHeight(RenderBox viewport) =>
      math.max(1, viewport.size.height - _covered);

  /// The space above the content of the block of a global index, as the last
  /// build laid it out.
  double Function(int g) _gapOf = (_) => 0;

  double? _lastWidth;
  TextScaler? _lastScaler;
  int _direction = 1;
  int? _currentChapter;
  bool _residencyScheduled = false;
  Timer? _reportTimer;
  TextLocation? _lastReported;

  // Who moves the text. The scroll notifications of a finger drag carry
  // drag details; a mouse wheel, a trackpad, the keyboard and a scrollbar do
  // not, so those are told from the pointer and key events that cause them.
  // A scroll the reader makes itself (`jumpTo`, restoring, relayout) has
  // none of these. Limit: a pointer held down (or a key press within
  // [readerUserInputWindow]) while the reader jumps itself counts as user.
  int _pointersDown = 0;
  bool _userInput = false;
  bool _userReported = false;
  bool _hasSelection = false;

  /// Whether text was selected when the current press began: the tap that
  /// clears a selection is not a tap on the paragraph.
  bool _selectionAtDown = false;
  Timer? _userInputTimer;

  // The marked text.
  final ValueNotifier<ReaderHighlight?> _noHighlight = ValueNotifier(null);
  late final AnimationController _highlightOpacity;
  Timer? _highlightTimer;

  /// Counts what was marked or ended, for a mark that waits for a scroll.
  int _highlightRequest = 0;

  int get _chapterCount => widget.source.manifest.chapters.length;
  int get _total => _starts.last;

  @override
  void initState() {
    super.initState();
    _highlightOpacity = AnimationController(
      vsync: this,
      duration: readerHighlightFade,
    );
    widget.controller?._state = this;
    _boot();
  }

  @override
  void didUpdateWidget(ReaderView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _endHighlight(fade: false);
      old.controller?.highlightListenable.value = null;
      old.controller?._state = null;
      widget.controller?._state = this;
    }
    if (old.source != widget.source) {
      _endHighlight(fade: false);
      _generation++;
      _loaded.clear();
      _loading.clear();
      _failed.clear();
      _back.clear();
      _ready = false;
      _boot();
      return;
    }
    if (old.appearance != widget.appearance) _reanchor();
  }

  @override
  void deactivate() {
    // The render tree is still there: report what a pending timer would.
    if (_reportTimer?.isActive ?? false) _report();
    super.deactivate();
  }

  @override
  void dispose() {
    _reportTimer?.cancel();
    _userInputTimer?.cancel();
    _highlightTimer?.cancel();
    // The rows are gone: nobody is told in the middle of this.
    final marked = widget.controller?.highlightListenable;
    if (marked?.value != null) marked!.value = null;
    _highlightOpacity.dispose();
    _noHighlight.dispose();
    widget.controller?._state = null;
    _generation++;
    _scroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- booting

  void _computeStarts() {
    final chapters = widget.source.manifest.chapters;
    final starts = <int>[0];
    for (final c in chapters) {
      starts.add(starts.last + math.max(0, c.blockCount));
    }
    _starts = starts;
  }

  int _chapterOf(int g) {
    var lo = 0;
    var hi = _chapterCount - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_starts[mid] <= g) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The nearest chapter at or after [c], else before it, that has blocks.
  int? _nonEmptyNear(int c) {
    final n = _chapterCount;
    for (var i = c; i < n; i++) {
      if (_starts[i + 1] > _starts[i]) return i;
    }
    for (var i = math.min(c, n - 1); i >= 0; i--) {
      if (_starts[i + 1] > _starts[i]) return i;
    }
    return null;
  }

  Future<void> _boot() async {
    final generation = _generation;
    _computeStarts();
    _bootFailed = false;
    final manifest = widget.source.manifest;
    final fitted = widget.initialLocation.clampedTo(manifest);
    final c = _nonEmptyNear(fitted.chapterIndex);
    if (c == null) {
      _ready = true;
      _empty = true;
      return;
    }
    _empty = false;
    final chapter = await _fetch(c);
    if (!mounted || generation != _generation) return;
    if (chapter == null) {
      setState(() => _bootFailed = true);
      return;
    }
    final start = c == fitted.chapterIndex
        ? fitted
        : TextLocation(chapterIndex: c);
    _land(c, chapter, start.blockIndex, start.charOffset);
  }

  Future<TextChapter?> _fetch(int c) async {
    final held = _loaded[c];
    if (held != null) return held.chapter;
    try {
      return await widget.source.loadChapter(c);
      // A failing opener is a failed chapter, never a crash of the reader.
    } on Object {
      return null;
    }
  }

  // ---------------------------------------------------------------- landing

  /// Makes [block] of chapter [c] the centre block and drops every other
  /// chapter from memory (the neighbour is loaded again after the first
  /// frame). [charOffset] is scrolled to after layout.
  void _land(
    int c,
    TextChapter chapter,
    int block,
    int charOffset, {
    ({double fraction, double anchor})? place,
  }) {
    final last = math.max(0, chapter.blocks.length - 1);
    final b = block.clamp(0, last);
    final length = chapter.blocks.isEmpty
        ? 0
        : chapter.blocks[b].plainText.length;
    _loaded
      ..clear()
      ..[c] = _Resident(chapter);
    _wanted = {c};
    _loading.clear();
    _failed.remove(c);
    _landing = _starts[c] + b;
    _intraChar = charOffset.clamp(0, length);
    _landPlace = place;
    _ready = true;
    if (_scroll.hasClients) {
      final position = _scroll.position;
      if (position is ScrollPositionWithSingleContext) position.goIdle();
      // jumpTo tells the viewport to lay out again; a silent correction is
      // not enough when the landing block is the same one as before (a jump
      // to the start of the chapter the view is already in).
      if (position.pixels != 0) {
        position.jumpTo(0);
      } else {
        position.correctPixels(0);
      }
    }
    setState(() {});
    _correctAfterLayout();
  }

  /// How many times the landing is corrected once the rows have been laid out
  /// at the new width, style and scale. Each pass measures the wanted place
  /// where it really is on screen and moves by the difference, so a layout
  /// that shifts the scroll offset by itself (the list above the landing
  /// block reports a correction when its rows measure differently from the
  /// estimate) only costs one more pass.
  static const _landingPasses = 4;

  void _correctAfterLayout() {
    final run = ++_landingRun;
    _landingOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _afterLanding(run, 1));
  }

  void _afterLanding(int run, int pass) {
    if (!mounted || run != _landingRun) return;
    final landedAt = _intraChar;
    var jumped = false;
    if (_scroll.hasClients) {
      // Where the wanted place is on screen NOW, whatever the offset is: the
      // offset is not 0 here when a layout corrected it after the landing.
      final place = _landPlace;
      final y = place != null
          ? _placeOffset(_landing, place.fraction, place.anchor)
          : landedAt > 0
          ? _offsetOfChar(_landing, landedAt)
          : _rowTop(_landing);
      if (y != null && y.abs() > 0.5) {
        final position = _scroll.position;
        if (position is ScrollPositionWithSingleContext) position.goIdle();
        _scroll.jumpTo(position.pixels + y);
        jumped = true;
      }
    }
    if (jumped && pass < _landingPasses) {
      // The rows move on the next layout only: measure again then.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _afterLanding(run, pass + 1),
      );
      return;
    }
    _landingOpen = false;
    _intraChar = 0;
    _landPlace = null;
    // After a jump the rows move on the next layout only: read the top line
    // then, so the line start remembered is the one the next turn will see.
    if (jumped) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && run == _landingRun) _rememberAnchor(landedAt);
      });
    } else {
      _rememberAnchor(landedAt);
    }
    _scheduleResidency();
    _scheduleReport();
    widget.controller?._changed();
  }

  /// How far below the top of the view the row of block [g] starts.
  double? _rowTop(int g) {
    final viewport = _viewportBox();
    final object = _registry[g]?.context.findRenderObject();
    if (viewport == null || object is! RenderBox || !object.hasSize) {
      return null;
    }
    return object.localToGlobal(Offset.zero, ancestor: viewport).dy;
  }

  // The character the view last landed on and the first character of the
  // line it then showed at the top. The top line starts earlier or later when
  // the width changes, so landing again on the line start alone would creep
  // backwards a line at a time with every rotation; while the top line is
  // still the one seen after that landing (nobody scrolled), the remembered
  // character is the place to keep.
  int? _anchorBlock;
  int _anchorChar = 0;
  int _anchorLineStart = 0;

  void _rememberAnchor(int landedAt) {
    final here = _currentLocation();
    if (here == null || landedAt <= 0) {
      _anchorBlock = null;
      return;
    }
    _anchorBlock = _starts[here.chapterIndex] + here.blockIndex;
    _anchorChar = landedAt;
    _anchorLineStart = here.charOffset;
  }

  int? _anchoredChar(TextLocation here) {
    if (_anchorBlock != _starts[here.chapterIndex] + here.blockIndex) {
      return null;
    }
    return here.charOffset == _anchorLineStart ? _anchorChar : null;
  }

  /// Re-lands at the block now at the top, before layout redoes the rows:
  /// used when the appearance, the width or the system text scale changed.
  void _reanchor() {
    if (!_ready || _empty) return;
    final here = _currentLocation();
    if (here == null) return;
    _landing = _starts[here.chapterIndex] + here.blockIndex;
    _landPlace = null;
    _intraChar = _anchoredChar(here) ?? here.charOffset;
    if (_scroll.hasClients) {
      final position = _scroll.position;
      if (position is ScrollPositionWithSingleContext) position.goIdle();
      position.correctPixels(0);
    }
    _correctAfterLayout();
  }

  // -------------------------------------------------------------- residency

  void _scheduleResidency() {
    if (_residencyScheduled) return;
    _residencyScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _residencyScheduled = false;
      _checkResidency();
    });
  }

  void _checkResidency() {
    if (!mounted || !_ready || _empty) return;
    final extent = _visibleRange();
    if (extent == null) return;
    final (top, bottom) = extent;
    final wanted = _wantedChapters(top, bottom);
    _wanted = wanted;
    final needed = {_chapterOf(top), _chapterOf(bottom)};
    final above = _chaptersWithRowsAbove();
    // A chapter nobody wants any more is dropped only when none of its blocks
    // is built above the top of the view: dropping those would change their
    // height and shift the text on screen. It stays (the cap allowing) until
    // it is out of reach; the next scroll event looks again.
    final stale = <int>[];
    for (final c in _loaded.keys) {
      if (wanted.contains(c)) continue;
      final missing = needed.where((n) => !_loaded.containsKey(n)).length;
      final room = _loaded.length - stale.length + missing <= 2;
      if (above.contains(c) && room) continue;
      stale.add(c);
    }
    _failed.removeWhere((c) => !wanted.contains(c));
    final top0 = _chapterOf(top);
    if (_currentChapter != top0) {
      _currentChapter = top0;
      widget.onChapterChanged?.call(top0);
      widget.controller?._changed();
    }
    if (stale.isNotEmpty) {
      setState(() {
        for (final c in stale) {
          _loaded.remove(c);
        }
      });
    }
    for (final c in wanted) {
      if (_loaded.containsKey(c) ||
          _loading.contains(c) ||
          _failed.contains(c)) {
        continue;
      }
      if (_loaded.length + _loading.length >= readerResidentChapters &&
          !needed.contains(c)) {
        continue;
      }
      _load(c);
    }
  }

  /// Chapters that have a built block entirely above the top of the view.
  Set<int> _chaptersWithRowsAbove() {
    final viewport = _viewportBox();
    if (viewport == null) return const {};
    return {
      for (final (g, _, bottom) in _rows(viewport))
        if (bottom <= 0.5) _chapterOf(g),
    };
  }

  Set<int> _wantedChapters(int top, int bottom) {
    final ct = _chapterOf(top);
    final cb = _chapterOf(bottom);
    final wanted = <int>{ct};
    if (cb != ct) {
      wanted.add(cb);
      return wanted;
    }
    final nearEnd = _starts[ct + 1] - 1 - bottom < readerPreloadBlocks;
    final nearStart = top - _starts[ct] < readerPreloadBlocks;
    int? next() {
      for (var i = ct + 1; i < _chapterCount; i++) {
        if (_starts[i + 1] > _starts[i]) return i;
      }
      return null;
    }

    int? previous() {
      for (var i = ct - 1; i >= 0; i--) {
        if (_starts[i + 1] > _starts[i]) return i;
      }
      return null;
    }

    final n = nearEnd ? next() : null;
    final p = nearStart ? previous() : null;
    if (n != null && p != null) {
      wanted.add(_direction >= 0 ? n : p);
    } else if (n != null) {
      wanted.add(n);
    } else if (p != null) {
      wanted.add(p);
    }
    return wanted;
  }

  Future<void> _load(int c) async {
    final generation = _generation;
    _loading.add(c);
    final chapter = await _fetch(c);
    if (!mounted || generation != _generation) return;
    _loading.remove(c);
    if (!_wanted.contains(c)) return;
    setState(() {
      if (chapter == null) {
        _failed.add(c);
        return;
      }
      // The cap wins: a chapter nobody wants is evicted to make room, even
      // one kept for a while because its blocks are just above the view.
      while (_loaded.length >= readerResidentChapters) {
        final victims = _loaded.keys.where((k) => !_wanted.contains(k));
        if (victims.isEmpty) return;
        _loaded.remove(victims.first);
      }
      _loaded[c] = _Resident(chapter);
    });
  }

  void _retry(int c) {
    setState(() => _failed.remove(c));
    _load(c);
  }

  // --------------------------------------------------------------- scrolling

  void _markUserInput() {
    _userInput = true;
    _userInputTimer?.cancel();
    _userInputTimer = Timer(readerUserInputWindow, () => _userInput = false);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyUpEvent && _scrollKeys.contains(event.logicalKey)) {
      _markUserInput();
    }
    return KeyEventResult.ignored;
  }

  void _checkUser(ScrollNotification n) {
    final moved =
        (n is ScrollUpdateNotification && (n.scrollDelta ?? 0) != 0) ||
        (n is ScrollStartNotification && n.dragDetails != null);
    if (!moved || !_ready || _empty) return;
    final byUser =
        _pointersDown > 0 ||
        _userInput ||
        (n is ScrollUpdateNotification && n.dragDetails != null) ||
        (n is ScrollStartNotification && n.dragDetails != null);
    if (!byUser || _userReported) return;
    _userReported = true;
    _userEpoch++;
    try {
      widget.onUserScroll?.call(_currentChapter);
    } on Object {
      // A failing listener never breaks scrolling.
    }
  }

  bool _onScroll(ScrollNotification n) {
    _checkUser(n);
    if (n is ScrollEndNotification && _pointersDown == 0) {
      _userReported = false;
    }
    if (n is ScrollUpdateNotification) {
      final d = n.scrollDelta ?? 0;
      if (d != 0) _direction = d > 0 ? 1 : -1;
    }
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      _scheduleResidency();
      _scheduleReport();
    }
    return false;
  }

  void _scheduleReport() {
    _reportTimer?.cancel();
    _reportTimer = Timer(readerPositionDebounce, _report);
  }

  void _report() {
    _reportTimer?.cancel();
    final callback = widget.onLocationChanged;
    if (callback == null || !_ready || _empty) return;
    final here = _currentLocation();
    if (here == null || here == _lastReported) return;
    _lastReported = here;
    callback(here);
  }

  // ------------------------------------------------- automatic placement

  /// The global index of block [block] of chapter [chapter], or null when
  /// there is no such block in the manifest.
  int? _globalOf(int chapter, int block) {
    if (chapter < 0 || chapter >= _chapterCount || block < 0) return null;
    final count = _starts[chapter + 1] - _starts[chapter];
    return block < count ? _starts[chapter] + block : null;
  }

  /// The row of block [g] as (top below the view's top, height), when it is
  /// built, measured and its chapter is in memory.
  (double, double)? _rowGeometry(int g) {
    if (_loaded[_chapterOf(g)] == null) return null;
    final viewport = _viewportBox();
    final object = _registry[g]?.context.findRenderObject();
    if (viewport == null ||
        object is! RenderBox ||
        !object.attached ||
        !object.hasSize ||
        object.size.height <= 0) {
      return null;
    }
    final top = object.localToGlobal(Offset.zero, ancestor: viewport).dy;
    return (top, object.size.height);
  }

  /// How far below the top of row [g] of height [height] the estimated place
  /// is for the place [fraction] down the block.
  double _placeEndIn(int g, double height, double fraction) {
    final top = _firstPadding(g) + _gapOf(g);
    return top + readerPlaceEnd(fraction, height - top - _lastPadding(g));
  }

  double _firstPadding(int g) => g == 0 ? readerTopPadding : 0;
  double _lastPadding(int g) =>
      g == _total - 1 ? readerBottomPadding + _covered : 0;

  /// How far the text must scroll for the place [fraction] down block [g] (the
  /// estimated place there) to sit at [anchor] of the page's
  /// height: positive moves forward (the text goes up), negative moves back.
  double? _placeOffset(int g, double fraction, double anchor) {
    final row = _rowGeometry(g);
    final viewport = _viewportBox();
    if (row == null || viewport == null) return null;
    final (top, height) = row;
    final place = _placeEndIn(g, height, fraction);
    var wanted = anchor * _pageHeight(viewport);
    // The first block of a chapter is never put lower than its own top at
    // the top of the view: the end of the chapter before it (and the
    // previous chapter's title in the chrome) is not shown above it.
    if (g == _starts[_chapterOf(g)]) wanted = math.min(wanted, place);
    return top + place - wanted;
  }

  ViewportFacts _factsOf(int chapter, int block, double fraction) {
    final g = _globalOf(chapter, block);
    final row = g == null || !_ready || _empty ? null : _rowGeometry(g);
    final viewport = _viewportBox();
    if (row == null || viewport == null || viewport.size.height <= 0) {
      return const ViewportFacts.notLaidOut();
    }
    final (top, height) = row;
    final h = _pageHeight(viewport);
    return ViewportFacts(
      markerFraction: (top + _placeEndIn(g!, height, fraction)) / h,
      blockInView: top + height > 0.5 && top < h,
    );
  }

  Future<ReaderPlacement> _placeAt({
    required int chapter,
    required int block,
    required double fraction,
    required double anchor,
    required bool animated,
    required Duration duration,
  }) async {
    if (!_ready || _empty || _bootFailed) return ReaderPlacement.unavailable;
    final generation = _generation;
    final c = chapter;
    if (c < 0 || c >= _chapterCount) return ReaderPlacement.unavailable;
    final count = _starts[c + 1] - _starts[c];
    if (count == 0) return ReaderPlacement.unavailable;
    final b = block.clamp(0, count - 1);
    final g = _starts[c] + b;
    // While a landing is not laid out yet, the rows are not where they will
    // be: land on the place instead of scrolling from the old layout.
    final offset = _scroll.hasClients && !_landingOpen
        ? _placeOffset(g, fraction, anchor)
        : null;
    if (offset != null) {
      final position = _scroll.position;
      final target = (position.pixels + offset).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() <= 0.5) {
        return ReaderPlacement.finished;
      }
      if (!animated || duration == Duration.zero) {
        if (position is ScrollPositionWithSingleContext) position.goIdle();
        _scroll.jumpTo(target);
        return ReaderPlacement.finished;
      }
      final epoch = _userEpoch;
      try {
        await _scroll.animateTo(
          target,
          duration: duration,
          curve: Curves.easeOut,
        );
      } on Object {
        return ReaderPlacement.unavailable;
      }
      return !mounted || _userEpoch != epoch
          ? ReaderPlacement.interrupted
          : ReaderPlacement.finished;
    }
    // Not built (another chapter, far away): land on it, as a jump does.
    final loaded = await _fetch(c);
    if (!mounted || generation != _generation || loaded == null) {
      return ReaderPlacement.unavailable;
    }
    _land(
      c,
      loaded,
      b,
      0,
      place: (fraction: fraction.clamp(0.0, 1.0), anchor: anchor),
    );
    widget.controller?._changed();
    return ReaderPlacement.finished;
  }

  // ---------------------------------------------------------- marking a text

  bool _highlight(ReaderHighlightTarget target) {
    final controller = widget.controller;
    final g = _globalOf(target.chapter, target.block);
    final viewport = _viewportBox();
    if (controller == null || g == null || !_ready || _empty) return false;
    // The rows are still those of the layout before a landing.
    if (_landingOpen || viewport == null || !_scroll.hasClients) return false;
    final blocks = _loaded[target.chapter]?.chapter.blocks;
    if (blocks == null || target.block >= blocks.length) return false;
    if (_rowGeometry(g) == null) return false;
    final block = blocks[target.block];
    final marked = ReaderHighlight.of(target, block);
    final all = _linesOf(g, (start: marked.start, end: marked.end));
    if (all.isEmpty) return false;
    final word = placeOfWord(block, target.word)?.word;
    final line =
        (word == null ? null : _linesOf(g, word).firstOrNull) ?? all.first;
    final page = _pageHeight(viewport);
    if (line.bottom < -page || line.top > 2 * page) return false;
    final position = _scroll.position;
    final to = (position.pixels + _scrollToShow(all, line, page)).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _endHighlight(fade: false);
    final asked = _highlightRequest;
    final epoch = _userEpoch;
    if ((to - position.pixels).abs() <= 0.5) {
      _mark(marked);
    } else if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
      _mark(marked);
    } else {
      unawaited(
        _scroll
            .animateTo(to, duration: kAutoScrollDuration, curve: Curves.easeOut)
            .then((_) {
              if (!mounted || epoch != _userEpoch) return;
              if (asked == _highlightRequest) _mark(marked);
            }),
      );
    }
    return true;
  }

  /// How far to scroll so that the lines [all] are on a page of height [page].
  /// The text follows the audio at [line], one of them: it stays between the
  /// top of the page and the place where following would scroll again, also
  /// when the first or the last lines do not fit then.
  static double _scrollToShow(List<Rect> all, Rect line, double page) {
    final top = all.first.top;
    final bottom = all.last.bottom;
    if (top >= -0.5 && bottom <= page + 0.5) return 0;
    final lowest = line.bottom - page * kAutoScrollZoneBottom;
    if (top < 0) {
      // Down, to the first line.
      final to = math.max(top, lowest);
      if (to < 0) return to;
    } else {
      // Up, to the last line.
      final to = math.min(bottom - page, top);
      if (to > 0) return to;
    }
    return line.top < 0
        ? line.top
        : line.bottom > page
        ? line.bottom - page
        : 0;
  }

  void _mark(ReaderHighlight marked) {
    widget.controller?.highlightListenable.value = marked;
    if (MediaQuery.disableAnimationsOf(context)) {
      _highlightOpacity.value = 1;
    } else {
      unawaited(_highlightOpacity.forward(from: 0));
    }
    _highlightTimer = Timer(readerHighlightTime, _endHighlight);
  }

  void _endHighlight({bool fade = true}) {
    _highlightRequest++;
    _highlightTimer?.cancel();
    _highlightTimer = null;
    final marked = widget.controller?.highlightListenable;
    if (marked == null || marked.value == null) return;
    if (!fade || MediaQuery.disableAnimationsOf(context)) {
      _highlightOpacity.value = 0;
      marked.value = null;
      return;
    }
    unawaited(
      _highlightOpacity.reverse().then((_) {
        // Not when another text was marked meanwhile.
        if (mounted && _highlightOpacity.isDismissed) marked.value = null;
      }),
    );
  }

  /// The lines of characters [part] of block [g], below the view's top.
  List<Rect> _linesOf(int g, TextPart part) {
    final viewport = _viewportBox();
    final row = _registry[g]?.context.findRenderObject();
    if (viewport == null || row == null) return const [];
    final lines = <Rect>[];
    void visit(RenderObject object) {
      if (object is! RenderReaderHighlight) return object.visitChildren(visit);
      final toView = object.getTransformTo(viewport);
      for (final line in object.linesOf(part.start, part.end)) {
        lines.add(MatrixUtils.transformRect(toView, line));
      }
    }

    visit(row);
    return lines;
  }

  // ---------------------------------------------------- reading the geometry

  RenderBox? _viewportBox() {
    final object = _viewportKey.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }

  Iterable<(int, double, double)> _rows(RenderBox viewport) sync* {
    for (final entry in _registry.entries) {
      final object = entry.value.context.findRenderObject();
      if (object is! RenderBox ||
          !object.attached ||
          !object.hasSize ||
          object.size.height <= 0) {
        continue;
      }
      final top = object.localToGlobal(Offset.zero, ancestor: viewport).dy;
      yield (entry.key, top, top + object.size.height);
    }
  }

  /// The first and last block index at least partly on screen.
  (int, int)? _visibleRange() {
    final viewport = _viewportBox();
    if (viewport == null) return null;
    int? first;
    int? last;
    var firstTop = double.infinity;
    var lastTop = -double.infinity;
    for (final (g, top, bottom) in _rows(viewport)) {
      if (bottom <= 0.5 || top >= viewport.size.height) continue;
      if (top < firstTop) {
        firstTop = top;
        first = g;
      }
      if (top > lastTop) {
        lastTop = top;
        last = g;
      }
    }
    if (first == null || last == null) return null;
    return (first, last);
  }

  TextLocation? _currentLocation() {
    final viewport = _viewportBox();
    if (viewport == null || !_ready || _empty) return null;
    int? first;
    var firstTop = double.infinity;
    for (final (g, top, bottom) in _rows(viewport)) {
      if (bottom <= 0.5 || top >= viewport.size.height) continue;
      if (top < firstTop) {
        firstTop = top;
        first = g;
      }
    }
    if (first == null) return null;
    final c = _chapterOf(first);
    final b = first - _starts[c];
    return TextLocation(
      chapterIndex: c,
      blockIndex: b,
      charOffset: _charAtTop(first, viewport),
    );
  }

  RenderParagraph? _paragraphOf(int g) {
    final c = _chapterOf(g);
    final resident = _loaded[c];
    if (resident == null) return null;
    final b = g - _starts[c];
    if (b >= resident.chapter.blocks.length) return null;
    final block = resident.chapter.blocks[b];
    if (block is! ParagraphBlock && block is! HeadingBlock) return null;
    final object = _registry[g]?.context.findRenderObject();
    if (object == null) return null;
    RenderParagraph? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderParagraph) {
        found = o;
        return;
      }
      o.visitChildren(visit);
    }

    visit(object);
    return found;
  }

  int _indentCharsOf(int g) {
    final c = _chapterOf(g);
    final resident = _loaded[c];
    final b = g - _starts[c];
    if (resident == null || b >= resident.chapter.blocks.length) return 0;
    return readerIndentChars(resident.chapter.blocks[b]);
  }

  /// The first character of the line at the top of the view in block [g].
  int _charAtTop(int g, RenderBox viewport) {
    final paragraph = _paragraphOf(g);
    if (paragraph == null || !paragraph.attached || !paragraph.hasSize) {
      return 0;
    }
    final paragraphTop = paragraph
        .localToGlobal(Offset.zero, ancestor: viewport)
        .dy;
    final dy = -paragraphTop;
    if (dy <= 0) return 0;
    final probe = Offset(0, math.min(dy, paragraph.size.height - 1));
    // The character at the near edge of that line is its first one.
    final edge = paragraph.textDirection == TextDirection.rtl
        ? paragraph.size.width
        : 0.0;
    final position = paragraph.getPositionForOffset(Offset(edge, probe.dy));
    return math.max(0, position.offset - _indentCharsOf(g));
  }

  /// How far below the top of the view the line holding [charOffset] of block
  /// [g] is, or null when it cannot be measured.
  double? _offsetOfChar(int g, int charOffset) {
    final viewport = _viewportBox();
    final paragraph = _paragraphOf(g);
    if (viewport == null || paragraph == null || !paragraph.hasSize) {
      return null;
    }
    final caret = paragraph.getOffsetForCaret(
      TextPosition(offset: charOffset + _indentCharsOf(g)),
      Rect.zero,
    );
    return paragraph.localToGlobal(Offset(0, caret.dy), ancestor: viewport).dy;
  }

  int _charAtGlobal(int g, Offset global) {
    final paragraph = _paragraphOf(g);
    if (paragraph == null || !paragraph.attached) return 0;
    final local = paragraph.globalToLocal(global);
    final position = paragraph.getPositionForOffset(local);
    return math.max(0, position.offset - _indentCharsOf(g));
  }

  // ------------------------------------------------------------------ links

  Future<void> _jump(TextLocation target, {required bool pushBack}) async {
    final generation = _generation;
    final manifest = widget.source.manifest;
    if (manifest.chapters.isEmpty) return;
    final fitted = target.clampedTo(manifest);
    final c = _nonEmptyNear(fitted.chapterIndex);
    if (c == null) return;
    final here = pushBack ? _currentLocation() : null;
    final chapter = await _fetch(c);
    if (!mounted || generation != _generation || chapter == null) return;
    if (here != null) _push(here);
    final place = c == fitted.chapterIndex
        ? fitted
        : TextLocation(chapterIndex: c);
    _land(c, chapter, place.blockIndex, place.charOffset);
    widget.controller?._changed();
  }

  void _push(TextLocation place) {
    _back.add(place);
    if (_back.length > readerMaxBackStack) _back.removeAt(0);
  }

  Future<void> _followInternal(InternalLinkTarget target) async {
    final generation = _generation;
    final c = widget.source.manifest.indexOfChapter(target.chapterId);
    if (c == null) return;
    final chapter = await _fetch(c);
    if (!mounted || generation != _generation || chapter == null) return;
    var block = 0;
    final anchor = target.anchorId;
    if (anchor != null) {
      final found = chapter.blockOfAnchor(anchor);
      // A link to a missing anchor goes nowhere.
      if (found == null) return;
      block = found;
    }
    if (chapter.blocks.isEmpty) return;
    final here = _currentLocation();
    if (here != null) _push(here);
    _land(c, chapter, block, 0);
    widget.controller?._changed();
    try {
      widget.onUserNavigated?.call(c);
    } on Object {
      // A failing listener never breaks a link.
    }
  }

  Future<void> _goBack() async {
    if (_back.isEmpty) return;
    final place = _back.removeLast();
    await _jump(place, pushBack: false);
    widget.controller?._changed();
  }

  void _onLink(TextLinkTarget target) {
    switch (target) {
      case InternalLinkTarget():
        _followInternal(target);
      case ExternalLinkTarget(:final url):
        unawaited(confirmExternalLink(context, url, widget.launcher));
    }
  }

  Future<void> _onTextTap(int g, Offset global) async {
    final c = _chapterOf(g);
    final here = TextLocation(
      chapterIndex: c,
      blockIndex: g - _starts[c],
      charOffset: _charAtGlobal(g, global),
    );
    // A tap while text is selected only ends the selection.
    if (_selectionAtDown || _hasSelection) {
      // A tap clears a selection (the selection area reports it, but not
      // always before this tap is handled), so the next tap is a paragraph tap.
      _selectionAtDown = false;
      _hasSelection = false;
      return;
    }
    final blocks = _loaded[c]?.chapter.blocks;
    final b = here.blockIndex;
    final excerpt = blocks == null || b < 0 || b >= blocks.length
        ? ''
        : paragraphExcerpt(blocks[b].plainText);
    ParagraphOffer offer;
    try {
      offer = widget.paragraphOffer?.call(here) ?? const ParagraphOffer();
    } on Object {
      offer = const ParagraphOffer();
    }
    final choice = await showModalBottomSheet<ParagraphChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ParagraphActionsSheet(excerpt: excerpt, offer: offer),
    );
    switch (choice) {
      case ParagraphChoice.hearingThis:
        widget.onHearingThis?.call(here);
      case ParagraphChoice.listenFromHere:
        widget.onListenFromHere?.call(here);
      case ParagraphChoice.clearChapter || ParagraphChoice.clearBook:
        widget.onClearCorrections?.call(choice!, here);
      case null:
        break;
    }
  }

  ParagraphOffer _offerAt(TextLocation here) {
    try {
      return widget.paragraphOffer?.call(here) ?? const ParagraphOffer();
    } on Object {
      return const ParagraphOffer();
    }
  }

  TextLocation _blockStart(int g) {
    final c = _chapterOf(g);
    return TextLocation(chapterIndex: c, blockIndex: g - _starts[c]);
  }

  /// The estimate's actions of the paragraph at [g] for a screen reader
  /// (spec "Accessibility of the estimate"): the same two actions as on the
  /// paragraph sheet, listed unless the sheet would not show them at all.
  List<(String, VoidCallback)> _estimateActions(int g) {
    final offer = _offerAt(_blockStart(g));
    return [
      if (widget.onHearingThis != null &&
          offer.hearingThis is! ParagraphActionHidden)
        (
          hearingThisLabel,
          () => _runParagraphAction(g, ParagraphChoice.hearingThis),
        ),
      if (widget.onListenFromHere != null &&
          offer.listenFromHere is! ParagraphActionHidden)
        (
          listenFromHereLabel,
          () => _runParagraphAction(g, ParagraphChoice.listenFromHere),
        ),
    ];
  }

  /// What the action does is what its entry on the paragraph sheet does; one
  /// that the sheet shows disabled says its reason instead.
  void _runParagraphAction(int g, ParagraphChoice choice) {
    final here = _blockStart(g);
    final offer = _offerAt(here);
    final state = choice == ParagraphChoice.hearingThis
        ? offer.hearingThis
        : offer.listenFromHere;
    switch (state) {
      case ParagraphActionDisabled(:final reason):
        announcerFor(context)(reason);
      case ParagraphActionHidden():
        break;
      case ParagraphActionEnabled():
        if (choice == ParagraphChoice.hearingThis) {
          widget.onHearingThis?.call(here);
        } else {
          widget.onListenFromHere?.call(here);
        }
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    _covered = MediaQuery.paddingOf(context).bottom;
    final styles = ReaderTextStyles.of(context, widget.appearance);
    final scaler = MediaQuery.textScalerOf(context);
    final rtl = isRightToLeftLanguage(widget.source.manifest.language);
    Widget body = ColoredBox(
      color: styles.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (_lastWidth != null &&
              _lastScaler != null &&
              ((width - _lastWidth!).abs() > 0.5 || _lastScaler != scaler)) {
            _reanchor();
          }
          _lastWidth = width;
          _lastScaler = scaler;
          return _content(context, styles, scaler, width);
        },
      ),
    );
    if (rtl) {
      body = Directionality(textDirection: TextDirection.rtl, child: body);
    }
    return PopScope(
      canPop: _back.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: body,
    );
  }

  Widget _content(
    BuildContext context,
    ReaderTextStyles styles,
    TextScaler scaler,
    double width,
  ) {
    if (_bootFailed) {
      return SafeArea(
        child: _Message(
          text: 'This part of the text could not be loaded.',
          action: 'Retry',
          actionKey: readerChapterRetryKey,
          onAction: () {
            setState(() => _bootFailed = false);
            _boot();
          },
        ),
      );
    }
    if (!_ready) {
      return SafeArea(
        child: Center(
          child: Semantics(
            label: 'Loading text',
            child: const CircularProgressIndicator(),
          ),
        ),
      );
    }
    if (_empty) {
      return const SafeArea(child: _Message(text: 'This text has no content.'));
    }
    final percent = widget.appearance.fontPercent / 100;
    final insetUnit = scaler.scale(readerInsetStep * percent);
    final spacingUnit = scaler.scale(readerSpacingStep * percent);
    final bodySize = scaler.scale(styles.body.fontSize ?? 18);
    final maxColumn = readerMaxColumn(styles, scaler);
    final column = math.min(width, maxColumn);
    final margin = styles.horizontalMargin;
    final textWidth = math.max(0.0, column - 2 * margin - readerGutterWidth);
    final placeholder =
        bodySize * (styles.body.height ?? 1.5) * readerPlaceholderLines;

    final markers = widget.controller?.markerListenable;

    double extraGap(int c, int b) =>
        b == 0 && c > 0 ? styles.paragraphSpacing * 3 : 0;

    double gapOf(int g) {
      final c = _chapterOf(g);
      final b = g - _starts[c];
      final blocks = _loaded[c]?.chapter.blocks;
      if (blocks == null || b >= blocks.length) return 0;
      return readerGapAbove(
        blocks[b],
        b == 0 ? null : blocks[b - 1],
        styles: styles,
        spacingUnit: spacingUnit,
        extra: extraGap(c, b),
      );
    }

    _gapOf = gapOf;

    Widget row(int g) {
      final c = _chapterOf(g);
      final b = g - _starts[c];
      final resident = _loaded[c];
      Widget child;
      if (resident == null || b >= resident.chapter.blocks.length) {
        child = _failed.contains(c) && b == 0
            ? _Message(
                text: 'This part of the text could not be loaded.',
                action: 'Retry',
                actionKey: readerChapterRetryKey,
                onAction: () => _retry(c),
              )
            : SizedBox(height: placeholder);
      } else {
        final blocks = resident.chapter.blocks;
        child = ReaderBlockView(
          block: blocks[b],
          previous: b == 0 ? null : blocks[b - 1],
          base: styles.body,
          onTextTap: (p) => _onTextTap(g, p),
          extraActions: _estimateActions(g),
          imageOrdinal: resident.imageOrdinals[b],
          imageCount: resident.imageCount,
          extraGapAbove: extraGap(c, b),
        );
      }
      return _Region(
        key: readerBlockKey(g),
        index: g,
        registry: _registry,
        child: ReaderRowAddress(
          chapter: c,
          block: b,
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxColumn),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: margin,
                  end: margin,
                  top: _firstPadding(g),
                  bottom: _lastPadding(g),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(key: readerGutterKey(g), width: readerGutterWidth),
                    Expanded(
                      child: markers == null
                          ? child
                          : ReaderMarkerLabel(
                              marker: markers,
                              chapter: c,
                              block: b,
                              enabled: resident != null,
                              child: child,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final landing = _landing;
    final env = ReaderEnv(
      styles: styles,
      insetUnit: insetUnit,
      spacingUnit: spacingUnit,
      columnWidth: textWidth,
      imageFile: widget.source.imageFile,
      onLink: _onLink,
      highlight: widget.controller?.highlightListenable ?? _noHighlight,
      highlightOpacity: _highlightOpacity,
      child: DefaultSelectionStyle(
        selectionColor: styles.selectionBackground,
        child: SelectionArea(
          onSelectionChanged: (content) =>
              _hasSelection = content != null && content.plainText.isNotEmpty,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) {
                if (_pointersDown == 0) _selectionAtDown = _hasSelection;
                _pointersDown++;
                _userReported = false;
              },
              onPointerUp: (_) =>
                  _pointersDown = math.max(0, _pointersDown - 1),
              onPointerCancel: (_) =>
                  _pointersDown = math.max(0, _pointersDown - 1),
              onPointerSignal: (_) => _markUserInput(),
              onPointerPanZoomStart: (_) => _markUserInput(),
              onPointerPanZoomUpdate: (_) => _markUserInput(),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: CustomScrollView(
                  key: _viewportKey,
                  controller: _scroll,
                  center: _centerKey,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(250),
                  slivers: [
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => row(landing - 1 - i),
                        childCount: landing,
                        addAutomaticKeepAlives: false,
                      ),
                    ),
                    SliverList(
                      key: _centerKey,
                      delegate: SliverChildBuilderDelegate(
                        (context, i) => row(landing + i),
                        childCount: _total - landing,
                        addAutomaticKeepAlives: false,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(child: env),
        if (_back.isNotEmpty)
          PositionedDirectional(
            start: 12,
            bottom: 12 + _covered,
            child: FilledButton.tonalIcon(
              key: readerBackKey,
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _goBack,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Back'),
            ),
          ),
      ],
    );
  }
}

/// Registers the block at [index] so the reader can measure it.
class _Region extends StatefulWidget {
  const _Region({
    super.key,
    required this.index,
    required this.registry,
    required this.child,
  });

  final int index;
  final Map<int, _RegionState> registry;
  final Widget child;

  @override
  State<_Region> createState() => _RegionState();
}

class _RegionState extends State<_Region> {
  @override
  void initState() {
    super.initState();
    widget.registry[widget.index] = this;
  }

  @override
  void dispose() {
    if (identical(widget.registry[widget.index], this)) {
      widget.registry.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    this.action,
    this.actionKey,
    this.onAction,
  });

  final String text;
  final String? action;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: actionKey,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: onAction,
                child: Text(action!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

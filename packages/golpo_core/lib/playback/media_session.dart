/// What Golpo publishes to the platform media session (Android
/// `MediaSession` and its notification, iOS `MPNowPlayingInfoCenter` and
/// remote commands), as platform-neutral values, and the pure mapping from
/// the engine's [PlaybackState] to them.
///
/// The app adapts these values to `audio_service`
/// (`app/lib/platform/audio/golpo_audio_handler.dart`); the
/// `MediaSessionController` decides when to publish and turns platform
/// commands into engine commands.
library;

import 'output/output_route.dart';
import 'playback_limits.dart';
import 'playback_state.dart';

/// The platform whose media controls are published. The action sets differ
/// (see [mediaSessionControls]).
enum MediaSessionPlatform {
  /// Android: `MediaStyle` notification and media session.
  android,

  /// iOS: lock screen and Control Centre card, remote commands.
  ios,
}

/// The processing state shown by the platform.
enum MediaSessionProcessing {
  /// Nothing loaded (or the session was stopped): no notification, no card.
  idle,

  /// A book is being opened.
  loading,

  /// Waiting for data while play is wanted.
  buffering,

  /// Loaded; [MediaSessionState.playing] tells whether sound is produced.
  ready,

  /// The end of the book was reached.
  completed,

  /// The book or a file failed; see [MediaSessionState.errorMessage].
  error,
}

/// A command the media controls can send (and the published controls carry).
enum MediaSessionCommand {
  /// Start or resume.
  play,

  /// Pause.
  pause,

  /// Seek to a position on the published scrubber (see
  /// [MediaSessionItem.duration] for its scope).
  seek,

  /// Skip back by the engine's skip back interval.
  rewind,

  /// Skip forward by the engine's skip forward interval.
  fastForward,

  /// Previous chapter (restarts the chapter when well into it).
  previousChapter,

  /// Next chapter.
  nextChapter,

  /// Stop: save, pause and remove the notification.
  stop,

  /// Add a bookmark at the current position (Android overflow action).
  addBookmark,
}

/// What the Add bookmark control shows after it was used: the platform has
/// no toast for a notification action, so the control itself changes (its
/// label and, in the app, its icon) for a few seconds.
enum BookmarkFeedback {
  /// Nothing happened lately.
  none,

  /// A bookmark was just created.
  added,

  /// There was a bookmark in that second already (not an error).
  existing,
}

/// One control button of the media controls.
final class MediaSessionControl {
  /// Creates a control.
  const MediaSessionControl(
    this.command,
    this.label, {
    this.enabled = true,
    this.feedback = BookmarkFeedback.none,
  });

  /// What the button sends.
  final MediaSessionCommand command;

  /// The label (content description), including the interval for skips:
  /// "Skip back 15 seconds".
  final String label;

  /// Whether the button works now (for example next chapter is disabled in
  /// the last chapter). Platforms without a disabled look omit it.
  final bool enabled;

  /// For Add bookmark: what the last use led to, shown until it expires.
  final BookmarkFeedback feedback;

  @override
  bool operator ==(Object other) =>
      other is MediaSessionControl &&
      other.command == command &&
      other.label == label &&
      other.enabled == enabled &&
      other.feedback == feedback;

  @override
  int get hashCode => Object.hash(command, label, enabled, feedback);

  @override
  String toString() =>
      'MediaSessionControl(${command.name}, "$label"${enabled ? '' : ', off'})';
}

/// The audio output the notification describes: an icon for the [kind] with
/// the device name as its description (Android 13 and later draw the
/// output switcher from the active route themselves; the app publishes the
/// route description beside the item, see `GolpoAudioHandler`).
final class MediaSessionOutput {
  /// Creates an output.
  const MediaSessionOutput({required this.kind, this.deviceName});

  /// The output of [route], or null when there is no output at all.
  static MediaSessionOutput? of(OutputRoute route) => route.available
      ? MediaSessionOutput(kind: route.kind, deviceName: route.name)
      : null;

  /// What kind of output it is.
  final OutputKind kind;

  /// The device name ("Buds"), when known.
  final String? deviceName;

  /// What the icon is described as: the device name, else the kind's name.
  String get description {
    final name = deviceName?.trim();
    return name == null || name.isEmpty ? kind.displayName : name;
  }

  /// The sentence a screen reader says, like the player's output label:
  /// "Output: Buds, Bluetooth", or "Output: Bluetooth" without a name.
  String get label {
    final name = description;
    final kindName = kind.displayName;
    return name == kindName ? 'Output: $kindName' : 'Output: $name, $kindName';
  }

  @override
  bool operator ==(Object other) =>
      other is MediaSessionOutput &&
      other.kind == kind &&
      other.deviceName == deviceName;

  @override
  int get hashCode => Object.hash(kind, deviceName);

  @override
  String toString() => 'MediaSessionOutput($kind, $deviceName)';
}

/// The single item of the session: the current book (there is no queue).
///
/// The scrubber covers the current chapter when the book has more than one
/// chapter ([chapterScoped]), else the whole book: an audiobook chapter is a
/// usable scrubber length where a 20-hour book is not, and the spec has the
/// controls "update the chapter title and times" on a chapter change.
final class MediaSessionItem {
  /// Creates an item.
  const MediaSessionItem({
    required this.id,
    required this.title,
    required this.duration,
    this.artist,
    this.album,
    this.subtitle,
    this.output,
    this.artwork,
    this.chapterIndex,
    this.chapterCount = 0,
    this.chapterScoped = false,
  });

  /// The book id.
  final String id;

  /// The book title.
  final String title;

  /// The author, when known.
  final String? artist;

  /// The current chapter title, when known.
  final String? album;

  /// The second line of the Android notification and the lock screen:
  /// "Chapter 3 · Bram Stoker" (see [mediaSessionSubtitle]), null when
  /// there is neither a chapter number nor an author.
  final String? subtitle;

  /// The current audio output (Android only), null when unknown or when
  /// there is none.
  final MediaSessionOutput? output;

  /// The artwork: a `file:` URI of the stored cover, or of the default
  /// Golpo artwork when the book has none; null when neither is available.
  final Uri? artwork;

  /// Length of the scrubber: the current chapter when [chapterScoped], else
  /// the book.
  final Duration duration;

  /// Zero-based index of the current chapter, when the book has chapters.
  final int? chapterIndex;

  /// Number of chapters (zero or one: no chapter navigation).
  final int chapterCount;

  /// Whether [duration] and published positions are relative to the
  /// current chapter.
  final bool chapterScoped;

  @override
  bool operator ==(Object other) =>
      other is MediaSessionItem &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.album == album &&
      other.subtitle == subtitle &&
      other.output == output &&
      other.artwork == artwork &&
      other.duration == duration &&
      other.chapterIndex == chapterIndex &&
      other.chapterCount == chapterCount &&
      other.chapterScoped == chapterScoped;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artist,
    album,
    subtitle,
    output,
    artwork,
    duration,
    chapterIndex,
    chapterCount,
    chapterScoped,
  );

  @override
  String toString() =>
      'MediaSessionItem($id, "$title", $artist, "$album", $duration, '
      'chapter $chapterIndex/$chapterCount, $artwork)';
}

/// The published playback state.
///
/// The platform extrapolates the shown position from [position],
/// [updateTime] and [speed] while [playing] in [MediaSessionProcessing.ready],
/// so the state is published on changes only, never per position tick.
final class MediaSessionState {
  /// Creates a state.
  const MediaSessionState({
    required this.processing,
    required this.playing,
    required this.position,
    required this.bufferedPosition,
    required this.speed,
    required this.updateTime,
    this.controls = const [],
    this.overflow = const [],
    this.compactIndices = const [],
    this.systemCommands = const {},
    this.errorMessage,
  });

  /// The idle state: no book, nothing shown.
  factory MediaSessionState.idle(DateTime now) => MediaSessionState(
    processing: MediaSessionProcessing.idle,
    playing: false,
    position: Duration.zero,
    bufferedPosition: Duration.zero,
    speed: 1,
    updateTime: now,
  );

  /// The processing state.
  final MediaSessionProcessing processing;

  /// Whether sound is wanted (playing or buffering). On Android this is
  /// what keeps the foreground service (and so background playback) alive.
  final bool playing;

  /// Position on the scrubber at [updateTime] (see
  /// [MediaSessionItem.chapterScoped]).
  final Duration position;

  /// How far the media is available. Books are local files, so this is the
  /// scrubber's whole length.
  final Duration bufferedPosition;

  /// Playback speed, so the platform advances the scrubber at that rate.
  final double speed;

  /// When [position] was true.
  final DateTime updateTime;

  /// The buttons, in display order (Android: at most five).
  final List<MediaSessionControl> controls;

  /// Controls that do not fit (Android: Add bookmark).
  final List<MediaSessionControl> overflow;

  /// Indices into the enabled [controls] shown in the compact notification
  /// (Android only).
  final List<int> compactIndices;

  /// Commands accepted without a button (the scrubber's seek).
  final Set<MediaSessionCommand> systemCommands;

  /// Shown in [MediaSessionProcessing.error].
  final String? errorMessage;

  /// Whether this state shows the notification or card.
  bool get visible => processing != MediaSessionProcessing.idle;

  /// The commands accepted now: enabled controls plus [systemCommands].
  Set<MediaSessionCommand> get commands => {
    for (final c in controls)
      if (c.enabled) c.command,
    ...systemCommands,
  };

  /// The control for [command], or null.
  MediaSessionControl? control(MediaSessionCommand command) {
    for (final c in [...controls, ...overflow]) {
      if (c.command == command) return c;
    }
    return null;
  }

  /// Where the platform shows the scrubber at [now], extrapolated like the
  /// platform does (capped at [bufferedPosition] when that is known).
  Duration positionAt(DateTime now) {
    if (!playing || processing != MediaSessionProcessing.ready) {
      return position;
    }
    final elapsed = now.difference(updateTime);
    final moved = Duration(
      microseconds: (elapsed.inMicroseconds * speed).round(),
    );
    final at = position + moved;
    return bufferedPosition > Duration.zero && at > bufferedPosition
        ? bufferedPosition
        : at;
  }

  /// Whether [other] differs in anything but the position and its time.
  bool sameShapeAs(MediaSessionState other) =>
      other.processing == processing &&
      other.playing == playing &&
      other.speed == speed &&
      other.bufferedPosition == bufferedPosition &&
      other.errorMessage == errorMessage &&
      _listEquals(other.controls, controls) &&
      _listEquals(other.overflow, overflow) &&
      _listEquals(other.compactIndices, compactIndices) &&
      other.systemCommands.length == systemCommands.length &&
      other.systemCommands.containsAll(systemCommands);

  @override
  String toString() =>
      'MediaSessionState(${processing.name}, '
      '${playing ? 'playing' : 'not playing'}, $position @ $updateTime, '
      '${speed}x, $controls${overflow.isEmpty ? '' : ' + $overflow'}'
      '${errorMessage == null ? '' : ', $errorMessage'})';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Where the session's values go: the platform media session (the
/// audio_service handler in the app, a fake in tests).
abstract interface class MediaSessionPort {
  /// Publishes the item; called when the book, chapter, artwork or scrubber
  /// length changes, and never with an equal item twice in a row.
  void publishItem(MediaSessionItem item);

  /// Publishes the state; called on changes only (see
  /// `MediaSessionController`).
  void publishState(MediaSessionState state);
}

/// What the controls offer besides the engine state.
final class MediaSessionOptions {
  /// Creates options.
  const MediaSessionOptions({
    required this.platform,
    this.chapterCommandsOnIos = false,
    this.bookmarks = false,
  });

  /// Android or iOS.
  final MediaSessionPlatform platform;

  /// iOS: publish previous and next chapter (which replace the skip buttons
  /// on the card). The spec enables them only while a Bluetooth or wired
  /// output is current; the route observation (tasks 2.6 and 2.12) sets it.
  /// Off by default, so the card keeps its skip buttons.
  final bool chapterCommandsOnIos;

  /// Whether "Add bookmark" is offered (Android overflow).
  final bool bookmarks;

  /// A copy with the given fields replaced.
  MediaSessionOptions copyWith({bool? chapterCommandsOnIos, bool? bookmarks}) =>
      MediaSessionOptions(
        platform: platform,
        chapterCommandsOnIos: chapterCommandsOnIos ?? this.chapterCommandsOnIos,
        bookmarks: bookmarks ?? this.bookmarks,
      );
}

/// The most buttons an Android media notification shows.
const int androidMaxControls = 5;

/// "Add bookmark", or what it says while it shows its [feedback].
String addBookmarkLabel(BookmarkFeedback feedback) => switch (feedback) {
  BookmarkFeedback.none => 'Add bookmark',
  BookmarkFeedback.added => 'Bookmark added',
  BookmarkFeedback.existing => 'Bookmark already here',
};

/// "Skip back 15 seconds".
String skipBackLabel(Duration interval) =>
    'Skip back ${interval.inSeconds} seconds';

/// "Skip forward 30 seconds".
String skipForwardLabel(Duration interval) =>
    'Skip forward ${interval.inSeconds} seconds';

/// The second line, "Chapter N · Author": the chapter number (one-based)
/// only when the book has more than one chapter, the author only when known,
/// both joined by " · ". A book without chapters shows the author alone, a
/// book without an author the chapter alone; with neither it is null.
String? mediaSessionSubtitle(PlaybackState state) {
  final author = mediaSessionText(state.book?.author);
  final index = state.chapterIndex;
  final parts = [
    if (hasChapterNavigation(state) && index != null) 'Chapter ${index + 1}',
    if (author != null && author.isNotEmpty) author,
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// What the notification and lock screen show for a book title: the title
/// as it is (Bengali and right-to-left text is passed through untouched,
/// apart from the cut of an overlong value, see [mediaSessionText]), except
/// that a missing title, or one that is only a file name, a path or a URL,
/// reads [PlaybackLimits.untitledBookTitle]. A file name must never reach
/// the screen reader or the lock screen.
String mediaSessionTitle(String? title) {
  final text = title?.trim() ?? '';
  if (text.isEmpty || _looksLikeLocation(text)) {
    return PlaybackLimits.untitledBookTitle;
  }
  return mediaSessionText(text) ?? PlaybackLimits.untitledBookTitle;
}

final RegExp _locationPattern = RegExp(
  r'^([a-z][a-z0-9+.\-]*://\S*|[a-z]:[\\/]\S*|[/\\]\S*|\S+\.'
  r'(mp3|m4a|m4b|aac|ogg|oga|opus|flac|wav|wma|aiff?|mp4|zip|epub))$',
  caseSensitive: false,
);

/// A single token that is a URL, an absolute path, or has an audio or
/// archive file extension. A title with spaces ("Part 1.5 of Dracula") is
/// never taken for a location.
bool _looksLikeLocation(String text) => _locationPattern.hasMatch(text);

/// [text] trimmed, cut to [PlaybackLimits.mediaSessionTextLimit] with a
/// trailing "…" when longer, and null when blank or null. The cut never
/// splits a surrogate pair or a letter from its combining marks (a Bengali
/// conjunct stays whole); nothing else in the text is changed.
String? mediaSessionText(String? text) {
  final value = text?.trim();
  if (value == null || value.isEmpty) return null;
  const limit = PlaybackLimits.mediaSessionTextLimit;
  if (value.length <= limit) return value;
  var cut = limit;
  while (cut > 0 && _joinsPrevious(value, cut)) {
    cut--;
  }
  return '${value.substring(0, cut).trimRight()}…';
}

/// Whether the unit at [i] cannot start a new character: a low surrogate,
/// a combining mark, a Bengali sign or a joiner, or the previous unit is
/// a virama or a joiner (which glue the next letter on).
bool _joinsPrevious(String s, int i) {
  final c = s.codeUnitAt(i);
  final prev = s.codeUnitAt(i - 1);
  return (c >= 0xDC00 && c <= 0xDFFF) ||
      _isMark(c) ||
      prev == 0x09CD ||
      prev == 0x200D;
}

bool _isMark(int c) =>
    (c >= 0x0300 && c <= 0x036F) ||
    c == 0x200C ||
    c == 0x200D ||
    (c >= 0x0981 && c <= 0x0983) ||
    c == 0x09BC ||
    (c >= 0x09BE && c <= 0x09CD) ||
    c == 0x09D7 ||
    c == 0x09E2 ||
    c == 0x09E3;

/// The sentence a screen reader says for the media notification: the title,
/// the chapter, the author and the play state, "Dracula, Chapter 3, by Bram
/// Stoker, playing". Android composes its own reading from the title, the
/// second line and the action labels (audio_service sets no content
/// description), so this is the contract those lines are tested against and
/// what a platform that takes one description should be given.
String mediaSessionSpokenSummary(
  MediaSessionItem item,
  MediaSessionState state,
) {
  final chapter = item.chapterIndex;
  final author = item.artist;
  final status = switch (state.processing) {
    MediaSessionProcessing.idle => null,
    MediaSessionProcessing.loading => 'loading',
    MediaSessionProcessing.error => 'stopped by an error',
    MediaSessionProcessing.completed => 'finished',
    _ => state.playing ? 'playing' : 'paused',
  };
  return [
    item.title,
    if (item.chapterCount > 1 && chapter != null) 'Chapter ${chapter + 1}',
    if (author != null) 'by $author',
    ?status,
  ].join(', ');
}

/// Whether [state]'s book has chapters to move between.
bool hasChapterNavigation(PlaybackState state) => state.chapterCount > 1;

/// The controls for [state] in display order, and the overflow.
///
/// - Android: previous chapter, rewind, play or pause, forward, next chapter
///   (at most [androidMaxControls]); the chapter buttons only when the book
///   has more than one chapter, next disabled in the last chapter. Add
///   bookmark goes to the overflow when [MediaSessionOptions.bookmarks].
/// - iOS: rewind, play or pause, forward; previous and next chapter only
///   with [MediaSessionOptions.chapterCommandsOnIos] (they replace the skip
///   buttons on the card). No overflow, no output icon.
///
/// Rewind and forward are labelled with the engine's intervals.
(List<MediaSessionControl>, List<MediaSessionControl>) mediaSessionControls(
  PlaybackState state, {
  required MediaSessionOptions options,
  required Duration skipBack,
  required Duration skipForward,
  BookmarkFeedback bookmarkFeedback = BookmarkFeedback.none,
}) {
  final playPause = state.isPlaying
      ? const MediaSessionControl(MediaSessionCommand.pause, 'Pause')
      : const MediaSessionControl(MediaSessionCommand.play, 'Play');
  final rewind = MediaSessionControl(
    MediaSessionCommand.rewind,
    skipBackLabel(skipBack),
  );
  final forward = MediaSessionControl(
    MediaSessionCommand.fastForward,
    skipForwardLabel(skipForward),
  );
  final chapters = hasChapterNavigation(state);
  final index = state.chapterIndex ?? 0;
  const previous = MediaSessionControl(
    MediaSessionCommand.previousChapter,
    'Previous chapter',
  );
  final next = MediaSessionControl(
    MediaSessionCommand.nextChapter,
    'Next chapter',
    enabled: index < state.chapterCount - 1,
  );
  switch (options.platform) {
    case MediaSessionPlatform.android:
      final controls = [
        if (chapters) previous,
        rewind,
        playPause,
        forward,
        if (chapters) next,
      ];
      assert(controls.length <= androidMaxControls, 'five actions at most');
      return (
        controls,
        [
          if (options.bookmarks)
            MediaSessionControl(
              MediaSessionCommand.addBookmark,
              addBookmarkLabel(bookmarkFeedback),
              feedback: bookmarkFeedback,
            ),
        ],
      );
    case MediaSessionPlatform.ios:
      final withChapters = chapters && options.chapterCommandsOnIos;
      return (
        [
          if (withChapters) previous,
          rewind,
          playPause,
          forward,
          if (withChapters) next,
        ],
        const [],
      );
  }
}

/// Android compact view: rewind, play or pause and forward, as indices into
/// the enabled [controls]. Empty on iOS.
List<int> compactIndicesFor(
  List<MediaSessionControl> controls,
  MediaSessionPlatform platform,
) {
  if (platform != MediaSessionPlatform.android) return const [];
  const compact = {
    MediaSessionCommand.rewind,
    MediaSessionCommand.play,
    MediaSessionCommand.pause,
    MediaSessionCommand.fastForward,
  };
  final enabled = [
    for (final c in controls)
      if (c.enabled) c,
  ];
  return [
    for (var i = 0; i < enabled.length; i++)
      if (compact.contains(enabled[i].command)) i,
  ];
}

/// The processing state and play flag the platform shows for [status].
(MediaSessionProcessing, bool) mediaSessionProcessing(PlaybackStatus status) =>
    switch (status) {
      PlaybackStatus.idle => (MediaSessionProcessing.idle, false),
      PlaybackStatus.loading => (MediaSessionProcessing.loading, false),
      PlaybackStatus.ready => (MediaSessionProcessing.ready, false),
      PlaybackStatus.playing => (MediaSessionProcessing.ready, true),
      PlaybackStatus.paused => (MediaSessionProcessing.ready, false),
      PlaybackStatus.buffering => (MediaSessionProcessing.buffering, true),
      // Waiting for a download looks like buffering: play is still wanted.
      PlaybackStatus.waiting => (MediaSessionProcessing.buffering, true),
      PlaybackStatus.completed => (MediaSessionProcessing.completed, false),
      PlaybackStatus.error => (MediaSessionProcessing.error, false),
    };

/// The user-facing message for an error state.
String mediaSessionErrorMessage(PlaybackError? error) {
  final file = error?.fileName;
  return switch (error?.kind) {
    PlaybackErrorKind.fileMissing || PlaybackErrorKind.missingFiles =>
      file == null ? 'A file of this book is missing' : '$file is missing',
    PlaybackErrorKind.notDownloaded =>
      file == null
          ? 'A file of this book is not downloaded'
          : '$file is not downloaded',
    PlaybackErrorKind.decode =>
      file == null
          ? 'A file of this book cannot be played'
          : '$file cannot be played',
    _ => 'Playback stopped because of an error',
  };
}

/// The item for [state], or null when no book is open. [artwork] is the
/// cover (or default artwork) URI chosen by the caller; [output] is the
/// current output (Android only).
MediaSessionItem? mediaSessionItem(
  PlaybackState state, {
  Uri? artwork,
  MediaSessionOutput? output,
}) {
  final book = state.book;
  final id = state.bookId;
  if (id == null) return null;
  final scoped = hasChapterNavigation(state);
  return MediaSessionItem(
    id: id,
    title: mediaSessionTitle(book?.title ?? state.error?.bookTitle),
    artist: mediaSessionText(book?.author),
    album: mediaSessionText(state.chapterTitle),
    subtitle: mediaSessionSubtitle(state),
    output: output,
    artwork: artwork,
    duration: scoped ? state.chapterDuration : state.total,
    chapterIndex: state.chapterIndex,
    chapterCount: state.chapterCount,
    chapterScoped: scoped,
  );
}

/// The book offered for media resumption: what the system media controls
/// may keep after the app process ends (Android: the item of the media
/// browser's "recent" root, which keeps a resume card in the shade and
/// survives a reboot; PLY-604).
final class MediaSessionResumeItem {
  /// Creates an item.
  const MediaSessionResumeItem({
    required this.id,
    required this.title,
    required this.position,
    required this.duration,
    this.artist,
    this.artwork,
  });

  /// The book id.
  final String id;

  /// The book title.
  final String title;

  /// The author, when known.
  final String? artist;

  /// The cover (or default artwork) URI, null when neither is available.
  final Uri? artwork;

  /// Where the book is, on the book timeline.
  final Duration position;

  /// The length of the book.
  final Duration duration;

  /// How much of the book was listened to, from 0 to 1 (the resume card's
  /// progress).
  double get progress {
    if (duration <= Duration.zero) return 0;
    return (position.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      other is MediaSessionResumeItem &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.artwork == artwork &&
      other.position == position &&
      other.duration == duration;

  @override
  int get hashCode =>
      Object.hash(id, title, artist, artwork, position, duration);

  @override
  String toString() =>
      'MediaSessionResumeItem($id, $title, $position of $duration)';
}

/// The book to offer for media resumption in [state], or null: only an
/// open book that can be resumed (ready, playing, buffering or paused) and
/// is not finished. Nothing while no book is loaded (never played, or the
/// book was deleted), while it is loading, at its end, or in an error (a
/// missing or broken file).
MediaSessionResumeItem? mediaSessionResumeItem(
  PlaybackState state, {
  Uri? artwork,
}) {
  final book = state.book;
  final id = state.bookId;
  if (book == null || id == null) return null;
  switch (state.status) {
    case PlaybackStatus.ready:
    case PlaybackStatus.playing:
    case PlaybackStatus.buffering:
    case PlaybackStatus.waiting:
    case PlaybackStatus.paused:
      break;
    case PlaybackStatus.idle:
    case PlaybackStatus.loading:
    case PlaybackStatus.completed:
    case PlaybackStatus.error:
      return null;
  }
  final total = state.total;
  if (total > Duration.zero && state.position >= total) return null;
  return MediaSessionResumeItem(
    id: id,
    title: mediaSessionTitle(book.title),
    artist: mediaSessionText(book.author),
    artwork: artwork,
    position: state.position,
    duration: total,
  );
}

/// The state published for [state] at [now].
MediaSessionState mediaSessionState(
  PlaybackState state, {
  required MediaSessionOptions options,
  required Duration skipBack,
  required Duration skipForward,
  required DateTime now,
  BookmarkFeedback bookmarkFeedback = BookmarkFeedback.none,
}) {
  if (state.status == PlaybackStatus.idle) return MediaSessionState.idle(now);
  final (processing, playing) = mediaSessionProcessing(state.status);
  final (controls, overflow) = mediaSessionControls(
    state,
    options: options,
    skipBack: skipBack,
    skipForward: skipForward,
    bookmarkFeedback: bookmarkFeedback,
  );
  final scoped = hasChapterNavigation(state);
  final length = scoped ? state.chapterDuration : state.total;
  return MediaSessionState(
    processing: processing,
    playing: playing,
    position: scoped ? state.positionInChapter : state.position,
    bufferedPosition: length,
    speed: state.speed,
    updateTime: now,
    controls: controls,
    overflow: overflow,
    compactIndices: compactIndicesFor(controls, options.platform),
    systemCommands: {
      if (length > Duration.zero) MediaSessionCommand.seek,
      MediaSessionCommand.stop,
    },
    errorMessage: processing == MediaSessionProcessing.error
        ? mediaSessionErrorMessage(state.error)
        : null,
  );
}

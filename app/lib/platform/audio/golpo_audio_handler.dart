import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:golpo_core/golpo_core.dart';

bool _fileExists(String path) => File(path).existsSync();

/// The name of the custom action behind the Add bookmark control, as
/// audio_service hands it to [GolpoAudioHandler.customAction].
const String addBookmarkActionName = 'addBookmark';

/// The status-bar-sized vector of the Add bookmark control
/// (`res/drawable/ic_action_add_bookmark.xml`, kept by `res/raw/keep.xml`).
const String addBookmarkIcon = 'drawable/ic_action_add_bookmark';

/// The same control right after it worked (a check mark on the bookmark,
/// `res/drawable/ic_action_bookmark_added.xml`).
const String bookmarkAddedIcon = 'drawable/ic_action_bookmark_added';

/// The audio_service handler: the single bridge between the platform media
/// session (Android media notification and `MediaSession`, iOS lock screen,
/// Control Centre and remote commands, headset buttons) and the one
/// [PlaybackEngine].
///
/// **Ownership.** The handler owns neither the player nor the engine. The
/// Riverpod scope owns both (`audioBackendProvider` holds the one
/// just_audio player, `playbackEngineProvider` the engine); the handler is
/// [attach]ed to that engine when the first book is played and forwards
/// every platform command to it. So playback started in the UI and commands
/// from the notification, a headset or the lock screen drive the same
/// engine, also when no UI is visible (the Flutter engine, and with it the
/// provider scope, stays alive with the service on Android because
/// `MainActivity` is an `AudioServiceActivity`).
///
/// **What it publishes** comes from golpo_core's [MediaSessionController]
/// (the mapping and the throttling live there, platform-neutral): the item
/// goes to [mediaItem] and the state to [playbackState], converted by
/// [toMediaItem] and [toPlaybackState]. The cover is a `file:` URI of the
/// stored cover, or of the default artwork when the book has none or the
/// file is gone; audio_service reads `file:` art directly (no download,
/// no cache) and Android downscales it (`artDownscaleWidth`).
///
/// **Notification content** (Android; the lock screen shows the same
/// metadata): the first line is the book title and the second line
/// "Chapter N · Author" ([MediaSessionItem.subtitle]), both as display
/// fields so the system uses them instead of its artist and album fallbacks;
/// the cover is the large icon; the item's duration and the playback
/// position feed the seek bar (`MediaAction.seek` is published). The output
/// route goes into the item's display description ("Output: Buds,
/// Bluetooth") and extras. What Android draws from it is the system's
/// business: see `docs/first-device-test.md`.
///
/// **Add bookmark** is a custom action in the overflow (after the five
/// buttons): [customAction] runs it through the controller, which calls
/// [addBookmark]. It works with no activity (headless) and a press that
/// arrives before [attach] is kept until [deliverPending].
///
/// **Commands**: play, pause, seek, rewind and fast forward (the engine's
/// skip intervals), skip to next and previous (chapters), stop, task
/// removed and notification dismissed go to the controller. Media buttons
/// ([click]) and [play] go through golpo_core's [MediaButtonController]
/// (task 2.5: a single hook press toggles after the press window, a double
/// press is next chapter, next and previous are chapters, and play with no
/// book loaded starts [openLastPlayed]). Without an attached engine every
/// command is ignored, except play and button presses before the first
/// [attach], which wait for [deliverPending] (task 2.8: the press that
/// started a killed app).
class GolpoAudioHandler extends svc.BaseAudioHandler
    implements MediaSessionPort {
  /// Creates the handler; nothing is published before [attach].
  GolpoAudioHandler({
    required this.platform,
    this.defaultArtwork,
    this.clock = const SystemClock(),
    this.coverExists = _fileExists,
    this.bookmarks = false,
    this.pressWindow = const Duration(milliseconds: 400),
    this.resumeAttachWait = const Duration(seconds: 10),
    this.stopSessionDelay = const Duration(milliseconds: 1500),
    this.configureSkipIntervals,
    this.appliedSkipBack,
    this.appliedSkipForward,
  });

  /// iOS (task 2.12): tells the platform plugin the skip intervals again
  /// after the user changed them. audio_service reads them once, in
  /// `AudioService.init` (`AudioServicePlugin.m` `configure`), and applies
  /// them to the card's buttons only when the command goes from disabled to
  /// enabled. After this call returns the handler republishes the state with
  /// rewind and forward left out and then in again, which is that
  /// transition. Null (Android, tests): nothing is done.
  final Future<void> Function(Duration skipBack, Duration skipForward)?
  configureSkipIntervals;

  /// The intervals `AudioService.init` was configured with (what the card
  /// carries now); null: the intervals of the engine at the first [attach].
  Duration? appliedSkipBack;

  /// See [appliedSkipBack].
  Duration? appliedSkipForward;

  StreamSubscription<void>? _intervalWatch;

  /// iOS: whether the chapter remote commands (next and previous track) are
  /// enabled. Set by the output route (on only for Bluetooth, wired or car
  /// output); remembered for a later attachment.
  bool get chapterCommands => _chapterCommands;
  bool _chapterCommands = false;

  /// Sets [chapterCommands] and republishes the controls. No effect on
  /// Android, whose notification always shows the chapter buttons.
  void updateChapterCommands(bool enabled) {
    _chapterCommands = enabled;
    _controller?.updateOptions(_options);
  }

  MediaSessionOptions get _options => MediaSessionOptions(
    platform: platform,
    bookmarks: bookmarks,
    chapterCommandsOnIos: _chapterCommands,
  );

  /// Which action set is published.
  final MediaSessionPlatform platform;

  /// The artwork for books without a cover.
  final Uri? defaultArtwork;

  /// Wall time for update times.
  final Clock clock;

  /// Tells whether a cover file still exists.
  final bool Function(String path) coverExists;

  /// Whether Add bookmark is offered (Android overflow).
  final bool bookmarks;

  /// The sleep timer that runs with the attached engine in this isolate, so
  /// it keeps counting with no UI (task 4.7). Set by the provider that owns
  /// both; the notification actions of a later task act on it.
  SleepTimer? sleepTimer;

  /// The speed the output really plays at ([MediaSessionController
  /// .playedSpeed]); call [refreshSpeed] when its answer changes. Applies to
  /// the current and to later attachments.
  double Function(double chosen)? get playedSpeed => _playedSpeed;
  set playedSpeed(double Function(double chosen)? value) {
    _playedSpeed = value;
    _controller?.playedSpeed = value;
  }

  double Function(double chosen)? _playedSpeed;

  /// Publishes the state again because [playedSpeed] answers differently.
  void refreshSpeed() => _controller?.refresh();

  MediaSessionController? _controller;
  MediaButtonController? _buttons;

  /// Starts the most recently listened book when a play button is pressed
  /// with no book loaded (null: nothing happens). Applies to the current and
  /// to later attachments.
  Future<void> Function()? get openLastPlayed => _openLastPlayed;
  set openLastPlayed(Future<void> Function()? value) {
    _openLastPlayed = value;
    _buttons?.openLastPlayed = value;
  }

  Future<void> Function()? _openLastPlayed;

  /// Adds a manual bookmark for the Add bookmark action (null: the action
  /// does nothing). Applies to the current and to later attachments.
  BookmarkAdder? get addBookmark => _addBookmark;
  set addBookmark(BookmarkAdder? value) {
    _addBookmark = value;
    _controller?.bookmarkAdder = value;
  }

  BookmarkAdder? _addBookmark;

  /// See [MediaSessionController.silenceVoice]; [stop] calls it as well.
  /// Applies to the current and to later attachments.
  bool Function()? get silenceVoice => _silenceVoice;
  set silenceVoice(bool Function()? value) {
    _silenceVoice = value;
    _controller?.silenceVoice = value;
  }

  bool Function()? _silenceVoice;

  /// Sets the current output route for the notification (Android shows it
  /// with the item); remembered for a later attachment.
  void updateRoute(OutputRoute route) {
    _route = route;
    _controller?.updateRoute(route);
  }

  OutputRoute? _route;

  /// The press window of the headset hook (default 400 ms).
  final Duration pressWindow;

  /// The controller of the attached engine, or null.
  MediaSessionController? get controller => _controller;

  /// The attached engine, or null.
  PlaybackEngine? get engine => _controller?.engine;

  /// Drives [engine] from now on and publishes its state. Attaching the
  /// engine already attached does nothing; another engine replaces it.
  Future<void> attach(PlaybackEngine engine) async {
    if (identical(_controller?.engine, engine)) return;
    await detach();
    _wasAttached = true;
    final controller = _controller = MediaSessionController(
      engine: engine,
      port: this,
      clock: clock,
      options: _options,
      defaultArtwork: defaultArtwork,
      coverExists: coverExists,
      bookmarkAdder: _addBookmark,
    );
    final route = _route;
    if (route != null) controller.updateRoute(route);
    controller.playedSpeed = _playedSpeed;
    controller.silenceVoice = _silenceVoice;
    controller.start();
    _watchSkipIntervals(engine);
    _buttons = MediaButtonController(
      controller: controller,
      clock: clock,
      openLastPlayed: _openLastPlayed,
      pressWindow: pressWindow,
    );
    if (!_firstAttach.isCompleted) _firstAttach.complete(controller);
  }

  /// Stops following the engine (the scope is going away). Publishes the
  /// idle state so the notification does not outlive the engine.
  Future<void> detach() async {
    final controller = _controller;
    if (controller == null) return;
    _controller = null;
    unawaited(_intervalWatch?.cancel());
    _intervalWatch = null;
    _stopTimer?.cancel();
    _stopTimer = null;
    _buttons?.dispose();
    _buttons = null;
    await controller.dispose();
    publishState(MediaSessionState.idle(clock.now()));
  }

  void _watchSkipIntervals(PlaybackEngine engine) {
    unawaited(_intervalWatch?.cancel());
    _intervalWatch = null;
    if (configureSkipIntervals == null) return;
    appliedSkipBack ??= engine.skipBackInterval;
    appliedSkipForward ??= engine.skipForwardInterval;
    _intervalWatch = engine.settingsChanges.listen(
      (_) => unawaited(_syncSkipIntervals(engine)),
    );
    unawaited(_syncSkipIntervals(engine));
  }

  Future<void> _syncSkipIntervals(PlaybackEngine engine) async {
    final configure = configureSkipIntervals;
    final back = engine.skipBackInterval;
    final forward = engine.skipForwardInterval;
    if (configure == null ||
        (back == appliedSkipBack && forward == appliedSkipForward)) {
      return;
    }
    appliedSkipBack = back;
    appliedSkipForward = forward;
    try {
      await configure(back, forward);
    } on Object {
      return; // The card keeps the old buttons; amounts are the engine's.
    }
    if (!identical(engine, _controller?.engine)) return;
    final state = playbackState.value;
    if (state.processingState == svc.AudioProcessingState.idle) return;
    // Rewind and forward off and on again: the plugin sets the preferred
    // intervals on the enable transition.
    playbackState.add(
      state.copyWith(
        controls: [
          for (final c in state.controls)
            if (c.action != svc.MediaAction.rewind &&
                c.action != svc.MediaAction.fastForward)
              c,
        ],
      ),
    );
    playbackState.add(state);
  }

  // MediaSessionPort.

  @override
  void publishItem(MediaSessionItem item) => mediaItem.add(toMediaItem(item));

  @override
  void publishState(MediaSessionState state) =>
      playbackState.add(toPlaybackState(state));

  // Platform commands.

  /// Play and button presses that arrived before [attach] (task 2.8), oldest
  /// first, at most [maxPendingPresses].
  ///
  /// After a cold start by the media service (Android: a press on the
  /// paused notification or a headset after the process was killed),
  /// audio_service queues the press natively until `AudioService.init` and
  /// hands it to this handler as soon as `init` created it, which is before
  /// the app could [attach] the engine. Such presses are kept here and run by
  /// [deliverPending] once the engine is attached (and the last book
  /// restored), so the press that woke the app is not lost. Other commands
  /// (pause, seek, skips) mean nothing without an engine and are ignored.
  final List<MediaButtonEvent> _pending = [];
  bool _wasAttached = false;

  /// How many presses are kept before [attach]; older ones are dropped.
  static const int maxPendingPresses = 4;

  /// Runs the presses that arrived before [attach], in order, through the
  /// button policy (so a play with no book loaded opens the last played
  /// book through [openLastPlayed]), then an Add bookmark that arrived the
  /// same way. Does nothing while detached. The app calls it after [attach]
  /// and after setting [openLastPlayed] and [addBookmark].
  Future<void> deliverPending() async {
    var played = false;
    while (_pending.isNotEmpty) {
      final buttons = _buttons;
      if (buttons == null) return;
      final event = _pending.removeAt(0);
      played = played || event == MediaButtonEvent.play;
      await buttons.press(event);
    }
    if (_pendingBookmark && _controller != null) {
      _pendingBookmark = false;
      await _run(MediaSessionCommand.addBookmark);
    }
    if (played && !_isPlayingOrStarting(engine?.state)) {
      await onWakePlayFailed?.call();
    }
  }

  /// Called by [deliverPending] when a play press that woke the app left
  /// nothing playing: the book the press meant is gone (deleted, finished,
  /// a missing file), typically a press on the system's resume card, which
  /// Android keeps after the book is gone and gives the app no way to
  /// remove (PLY-604). The app shows a notice. Never called for a headset
  /// hook press (it toggles after the press window).
  Future<void> Function()? onWakePlayFailed;

  static bool _isPlayingOrStarting(PlaybackState? s) => switch (s?.status) {
    PlaybackStatus.playing ||
    PlaybackStatus.buffering ||
    PlaybackStatus.loading => true,
    _ => false,
  };

  bool _pendingBookmark = false;

  Future<void> _press(MediaButtonEvent event) {
    final buttons = _buttons;
    if (buttons != null) return buttons.press(event);
    // Only a handler that never had an engine waits for one; after [detach]
    // (the scope went away) presses are ignored as before.
    if (_wasAttached) return Future.value();
    if (_pending.length == maxPendingPresses) _pending.removeAt(0);
    _pending.add(event);
    return Future.value();
  }

  Future<void> _run(MediaSessionCommand command, {Duration? position}) =>
      _controller?.handle(command, position: position) ?? Future.value();

  /// Play from the notification, the lock screen or a play key. Kept until
  /// [attach] when no engine is attached yet (see [deliverPending]).
  @override
  Future<void> play() => _press(MediaButtonEvent.play);

  /// A headset or Bluetooth button: the hook ([svc.MediaButton.media]) is
  /// counted by the press window, next and previous are chapters. Kept
  /// until [attach] when no engine is attached yet.
  @override
  Future<void> click([svc.MediaButton button = svc.MediaButton.media]) =>
      _press(switch (button) {
        svc.MediaButton.media => MediaButtonEvent.hook,
        svc.MediaButton.next => MediaButtonEvent.next,
        svc.MediaButton.previous => MediaButtonEvent.previous,
      });

  /// The custom actions of the notification: Add bookmark. Never throws
  /// into the platform. Before the first [attach] (a killed app started by
  /// a press on the notification's overflow action) the request waits for
  /// [deliverPending]; after [detach] it is ignored.
  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name != addBookmarkActionName) return super.customAction(name, extras);
    try {
      if (_controller != null) {
        await _run(MediaSessionCommand.addBookmark);
      } else if (!_wasAttached) {
        _pendingBookmark = true;
      }
    } on Object {
      // The platform must never see an error from a notification action.
    }
    return null;
  }

  @override
  Future<void> pause() => _run(MediaSessionCommand.pause);

  @override
  Future<void> seek(Duration position) =>
      _run(MediaSessionCommand.seek, position: position);

  @override
  Future<void> rewind() => _run(MediaSessionCommand.rewind);

  @override
  Future<void> fastForward() => _run(MediaSessionCommand.fastForward);

  @override
  Future<void> skipToNext() => _run(MediaSessionCommand.nextChapter);

  @override
  Future<void> skipToPrevious() => _run(MediaSessionCommand.previousChapter);

  /// Pauses (saving the position) at once, then, [stopSessionDelay] later
  /// and unless playback started again, ends the session: the notification
  /// goes and Android ends the service.
  ///
  /// **Why the delay** (PLY-604). Hiding the paused card in Android's media
  /// controls sends stop and removes the card a moment later (the hide
  /// animation). Golpo is resumable, so a notification removed before that
  /// turns the card into a resume card, which looked as if the hidden card
  /// came back on its own. Ending the session after the system UI removed
  /// the card leaves nothing to convert.
  @override
  Future<void> stop() async {
    final controller = _controller;
    if (controller == null) return super.stop();
    _silenceVoice?.call();
    final engine = controller.engine;
    if (engine.state.isPlaying) await engine.pause();
    _stopTimer?.cancel();
    _stopTimer = clock.schedule(stopSessionDelay, () {
      _stopTimer = null;
      if (!identical(_controller, controller) || engine.state.isPlaying) return;
      unawaited(controller.stop());
    });
  }

  /// How long [stop] waits before it ends the session.
  final Duration stopSessionDelay;

  Timer? _stopTimer;

  /// Swiped from recents: a playing book goes on with its notification; a
  /// paused one is saved and the service stops (spec: "Android notification
  /// keeps the service alive").
  @override
  Future<void> onTaskRemoved() async {
    await _controller?.onTaskRemoved();
  }

  /// The paused notification was swiped away: stop (the default).
  @override
  Future<void> onNotificationDeleted() => stop();

  /// Media resumption (Android, PLY-604): the "recent" root holds the book to
  /// resume ([MediaSessionController.resumeItem]) as one playable item, or
  /// nothing. Any other root is empty: no browse tree (Android Auto and car
  /// head units are deferred).
  ///
  /// **Why.** When the app process ends (killed in the background, or after
  /// a reboot), Android's system UI drops the media card of a dead session
  /// unless the app is resumable: while the session is alive it binds this
  /// service's media browser with the recent hint (audio_service answers
  /// with the [svc.AudioService.recentRootId] root) and asks for its
  /// children; an empty list ("No children found") means "cannot resume"
  /// and the card goes with the process, whichever way the book was paused.
  /// With an item the card becomes a resume card. Its play button binds the
  /// service again (which starts a killed app without UI, see
  /// [deliverPending]) and sends prepare and play: the same restore-after-
  /// kill path as a press on the notification. After a reboot the system UI
  /// asks again; the app restores the last book, then `AudioService.init`
  /// hands the queued request over.
  ///
  /// A request that arrives before the first [attach] (a cold start by the
  /// system UI) waits up to [resumeAttachWait] for the restore to attach
  /// the engine; after [detach] there is nothing to offer.
  @override
  Future<List<svc.MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId != svc.AudioService.recentRootId) return const [];
    var controller = _controller;
    if (controller == null && !_wasAttached) {
      controller = await _firstAttach.future.timeout(
        resumeAttachWait,
        onTimeout: () => null,
      );
    }
    final item = controller?.resumeItem;
    if (item == null) return const [];
    final artwork = item.artwork;
    final share = shareArtwork;
    final shared = artwork == null || share == null
        ? artwork
        : await share(artwork);
    return [toResumeMediaItem(item, artwork: shared)];
  }

  /// Turns the item's `file:` artwork into a URI the system UI can read
  /// (Android: a granted `content:` URI); null leaves the artwork as it is.
  /// The resume card is drawn by the system UI, which cannot read Golpo's
  /// private files.
  Future<Uri?> Function(Uri artwork)? shareArtwork;

  /// How long a recent-root request waits for the first [attach].
  final Duration resumeAttachWait;

  final Completer<MediaSessionController?> _firstAttach = Completer();
}

/// The description extra with the completion status (androidx
/// `MediaConstants.DESCRIPTION_EXTRAS_KEY_COMPLETION_STATUS`); the system UI
/// reads it with `getInt`, so it must stay a small int.
const String completionStatusExtra = 'android.media.extra.PLAYBACK_STATUS';

/// The description extra with the fraction listened, 0 to 1 (androidx
/// `MediaConstants.DESCRIPTION_EXTRAS_KEY_COMPLETION_PERCENTAGE`), read with
/// `getDouble`.
const String completionPercentageExtra =
    'androidx.media.MediaItem.Extras.COMPLETION_PERCENTAGE';

/// [completionStatusExtra] values (androidx `MediaConstants`).
const int completionStatusNotPlayed = 0;

/// See [completionStatusNotPlayed].
const int completionStatusPartiallyPlayed = 1;

/// The audio_service browse item for the book to resume: playable, with the
/// title, author, artwork ([artwork] when given, else the item's) and the
/// completion extras the system UI uses for the resume card's progress bar.
svc.MediaItem toResumeMediaItem(MediaSessionResumeItem item, {Uri? artwork}) =>
    svc.MediaItem(
      id: item.id,
      title: item.title,
      artist: item.artist,
      artUri: artwork ?? item.artwork,
      duration: item.duration,
      playable: true,
      displayTitle: item.title,
      displaySubtitle: item.artist,
      extras: {
        completionStatusExtra: item.position > Duration.zero
            ? completionStatusPartiallyPlayed
            : completionStatusNotPlayed,
        completionPercentageExtra: item.progress,
      },
    );

/// The audio_service item for [item].
svc.MediaItem toMediaItem(MediaSessionItem item) => svc.MediaItem(
  id: item.id,
  title: item.title,
  artist: item.artist,
  album: item.album,
  artUri: item.artwork,
  duration: item.duration,
  displayTitle: item.title,
  displaySubtitle: item.subtitle,
  displayDescription: item.output?.label,
  extras: {
    'chapterIndex': ?item.chapterIndex,
    'chapterCount': item.chapterCount,
    'chapterScoped': item.chapterScoped,
    if (item.output case final output?) ...{
      'outputKind': output.kind.name,
      'outputDescription': output.description,
    },
  },
);

/// The audio_service processing state for [processing].
svc.AudioProcessingState toProcessingState(MediaSessionProcessing processing) =>
    switch (processing) {
      MediaSessionProcessing.idle => svc.AudioProcessingState.idle,
      MediaSessionProcessing.loading => svc.AudioProcessingState.loading,
      MediaSessionProcessing.buffering => svc.AudioProcessingState.buffering,
      MediaSessionProcessing.ready => svc.AudioProcessingState.ready,
      MediaSessionProcessing.completed => svc.AudioProcessingState.completed,
      MediaSessionProcessing.error => svc.AudioProcessingState.error,
    };

/// The audio_service control for [control], or null for a command that has
/// no platform control (the scrubber's seek).
///
/// The icons are audio_service's own drawables, except Add bookmark's,
/// which are Golpo's (a custom action, see [addBookmarkActionName]). On
/// Android 13 and later audio_service turns rewind, fast forward and the
/// custom action into session custom actions; the system lays out previous,
/// play or pause and next in fixed slots and puts custom actions in the
/// remaining ones in order, so rewind and forward come first and Add
/// bookmark, last, is the one that overflows when all five buttons show.
svc.MediaControl? toMediaControl(MediaSessionControl control) {
  final (icon, action) = switch (control.command) {
    MediaSessionCommand.play => ('play_arrow', svc.MediaAction.play),
    MediaSessionCommand.pause => ('pause', svc.MediaAction.pause),
    MediaSessionCommand.rewind => ('fast_rewind', svc.MediaAction.rewind),
    MediaSessionCommand.fastForward => (
      'fast_forward',
      svc.MediaAction.fastForward,
    ),
    MediaSessionCommand.previousChapter => (
      'skip_previous',
      svc.MediaAction.skipToPrevious,
    ),
    MediaSessionCommand.nextChapter => (
      'skip_next',
      svc.MediaAction.skipToNext,
    ),
    MediaSessionCommand.stop => ('stop', svc.MediaAction.stop),
    MediaSessionCommand.addBookmark => (null, null),
    MediaSessionCommand.seek => (null, null),
  };
  if (control.command == MediaSessionCommand.addBookmark) {
    return svc.MediaControl.custom(
      androidIcon: control.feedback == BookmarkFeedback.none
          ? addBookmarkIcon
          : bookmarkAddedIcon,
      label: control.label,
      name: addBookmarkActionName,
    );
  }
  if (icon == null || action == null) return null;
  return svc.MediaControl(
    androidIcon: 'drawable/audio_service_$icon',
    label: control.label,
    action: action,
  );
}

/// The audio_service action for a system command.
svc.MediaAction? _systemAction(MediaSessionCommand command) =>
    switch (command) {
      MediaSessionCommand.seek => svc.MediaAction.seek,
      MediaSessionCommand.stop => svc.MediaAction.stop,
      _ => null,
    };

/// The audio_service state for [state]. Disabled controls are left out
/// (the platforms have no disabled look), so the compact indices refer to
/// the enabled ones. The overflow (Add bookmark) follows the controls, so
/// those indices stay valid. Play/pause toggling is always accepted, for
/// headset buttons.
svc.PlaybackState toPlaybackState(MediaSessionState state) {
  final controls = [
    for (final c in state.controls)
      if (c.enabled) ?toMediaControl(c),
    for (final c in state.overflow) ?toMediaControl(c),
  ];
  return svc.PlaybackState(
    processingState: toProcessingState(state.processing),
    playing: state.playing,
    controls: controls,
    androidCompactActionIndices: state.compactIndices.isEmpty
        ? null
        : state.compactIndices,
    systemActions: {
      svc.MediaAction.playPause,
      for (final c in state.systemCommands) ?_systemAction(c),
    },
    updatePosition: state.position,
    bufferedPosition: state.bufferedPosition,
    speed: state.speed,
    updateTime: state.updateTime,
    errorMessage: state.errorMessage,
  );
}

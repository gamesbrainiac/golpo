/// When Golpo listens (change locate-by-listening, design D5): one pure
/// function, so that every reason to leave a recognition out can be read and
/// tested in one place.
library;

import 'speech_window_recogniser.dart';

/// What asks for a recognition.
enum ListeningTrigger {
  /// Playback has been paused for [ListeningPolicy.pressDelay].
  pause,

  /// Playback has gone on for [ListeningPolicy.pressDelay].
  play,

  /// The Text tab was opened.
  textOpened,
}

/// Why nothing is recognised.
enum ListeningSkip {
  /// The switch is off.
  switchedOff,

  /// The app is not in the foreground, or the screen is off.
  inBackground,

  /// The Text tab is not showing.
  textHidden,

  /// The book is not loaded in the player, or its length is not known.
  noAudio,

  /// No text is linked, or it cannot be searched yet.
  noText,

  /// Play or pause was pressed again before the first one counted.
  pressedAgain,

  /// The sleep timer is about to pause the book, or has paused it: the
  /// listener is falling asleep.
  sleepTimer,

  /// One long file without chapters, and the estimate over the whole book is
  /// off: a place could not be used.
  wholeBookOff,

  /// The file with the seconds before the position is not on the device.
  audioNotOnDevice,

  /// The device has answered that it cannot tell exactly where in this file
  /// the player is. Another file of the same book may do.
  fileUnsuitable,

  /// Too few seconds since the start of the chapter or of the file.
  tooLittleAudio,

  /// The same seconds were just tried.
  alreadyTried,

  /// The device has no recognition of its own.
  deviceUnsupported,

  /// The device cannot recognise the language of the text.
  languageUnsupported,

  /// The language data is not on the device.
  needsDownload,

  /// The system has not asked for its permission yet.
  needsPermission,

  /// The listener refused the permission.
  permissionRefused,

  /// See [SpeechSupport.microphoneRisk].
  microphoneRisk,

  /// The audio chapter has no estimate that a place could correct.
  noEstimate,

  /// A correction point of either kind is near: the place is sure already.
  pointNear,

  /// The device is in low power mode.
  lowPower,

  /// The device is hot.
  hot,
}

/// What is known when the decision is made. A null fact is not known yet and
/// does not decide: the caller finds out the facts that cost something only
/// after the free ones have let the recognition pass, and asks again.
final class ListeningFacts {
  /// The facts.
  const ListeningFacts({
    this.enabled = false,
    this.foreground = false,
    this.textShown = false,
    this.hasAudio = false,
    this.hasText = false,
    this.playing,
    this.sleepTimer = false,
    this.wholeBookOff,
    this.onDevice = false,
    this.fileUnsuitable = false,
    this.windowLength = Duration.zero,
    this.triedHere = false,
    this.support,
    this.hasEstimate,
    this.pointNear,
    this.load,
  });

  /// The switch is on.
  final bool enabled;

  /// The app is in the foreground and the screen on.
  final bool foreground;

  /// The Text tab is showing.
  final bool textShown;

  /// The book is loaded and its length known.
  final bool hasAudio;

  /// The linked text can be searched.
  final bool hasText;

  /// Sound is wanted. Null once the recognition has begun: its seconds stay
  /// true whatever is pressed then.
  final bool? playing;

  /// The sleep timer fades the sound or has paused the book.
  final bool sleepTimer;

  /// See [ListeningSkip.wholeBookOff].
  final bool? wholeBookOff;

  /// The file of the window is complete on the device.
  final bool onDevice;

  /// See [ListeningSkip.fileUnsuitable].
  final bool fileUnsuitable;

  /// How many seconds there are.
  final Duration windowLength;

  /// See [ListeningSkip.alreadyTried].
  final bool triedHere;

  /// What the device answered for the language of the text.
  final SpeechSupport? support;

  /// The audio chapter has an estimate.
  final bool? hasEstimate;

  /// A correction point of either kind lies within
  /// [ListeningPolicy.nearPoint].
  final bool? pointNear;

  /// Low power mode and heat.
  final DeviceLoad? load;
}

/// The rules.
abstract final class ListeningPolicy {
  /// How long play or pause lasts before it counts: a double tap costs
  /// nothing.
  static const pressDelay = Duration(seconds: 1);

  /// A recognition that takes longer is cancelled.
  static const timeLimit = Duration(seconds: 10);

  /// The same on Android, whose recogniser needs the audio at a pace: 15
  /// seconds take 5.3, and after an empty answer once more 15.4 at normal speed
  /// (design D6). It may also take up to 3 seconds to begin to read, usually
  /// 0.5. Only when both tries begin that late can the second one run out of
  /// this limit; that counts as nothing.
  static const timeLimitAndroid = Duration(seconds: 25);

  /// No recognition with a correction point this near, in audio.
  static const nearPoint = Duration(seconds: 60);

  /// No second recognition this near to one that was cancelled or found
  /// nothing: most of its seconds would be the same.
  static const nearAttempt = SpeechWindowRequest.usualLength;

  /// Why [trigger] starts nothing, or null when nothing in [facts] speaks
  /// against it.
  static ListeningSkip? skip(ListeningTrigger trigger, ListeningFacts facts) {
    final f = facts;
    if (!f.enabled) return ListeningSkip.switchedOff;
    if (!f.foreground) return ListeningSkip.inBackground;
    if (!f.textShown) return ListeningSkip.textHidden;
    if (!f.hasAudio) return ListeningSkip.noAudio;
    if (!f.hasText) return ListeningSkip.noText;
    if (f.playing case final playing?
        when trigger != ListeningTrigger.textOpened &&
            playing != (trigger == ListeningTrigger.play)) {
      return ListeningSkip.pressedAgain;
    }
    if (f.sleepTimer) return ListeningSkip.sleepTimer;
    // Before what is known only here and now: it holds for the whole book.
    switch (f.support) {
      case SpeechSupport.deviceUnsupported:
        return ListeningSkip.deviceUnsupported;
      case SpeechSupport.languageUnsupported:
        return ListeningSkip.languageUnsupported;
      case SpeechSupport.permissionRefused:
        return ListeningSkip.permissionRefused;
      case SpeechSupport.microphoneRisk:
        return ListeningSkip.microphoneRisk;
      case SpeechSupport.needsPermission:
        return ListeningSkip.needsPermission;
      case SpeechSupport.needsDownload:
        return ListeningSkip.needsDownload;
      case SpeechSupport.ready || null:
    }
    if (f.wholeBookOff ?? false) return ListeningSkip.wholeBookOff;
    if (!(f.hasEstimate ?? true)) return ListeningSkip.noEstimate;
    // Before what speaks against recognising: a place that is sure needs none.
    switch (f.pointNear) {
      case true:
        return ListeningSkip.pointNear;
      case null:
        return null;
      case false:
    }
    if (!f.onDevice) return ListeningSkip.audioNotOnDevice;
    if (f.fileUnsuitable) return ListeningSkip.fileUnsuitable;
    if (f.windowLength < SpeechWindowRequest.shortestAutomatic) {
      return ListeningSkip.tooLittleAudio;
    }
    if (f.triedHere) return ListeningSkip.alreadyTried;
    if (f.load?.lowPower ?? false) return ListeningSkip.lowPower;
    if (f.load?.hot ?? false) return ListeningSkip.hot;
    return null;
  }
}

/// The port through which the device turns a few seconds of an audiobook file
/// into words (change locate-by-listening, design D1).
library;

/// What the device can do for one language, now.
enum SpeechSupport {
  /// [SpeechWindowRecogniser.recognise] can run without any question.
  ready,

  /// The language is supported, but the system has not loaded its data yet.
  /// [SpeechWindowRecogniser.prepare] loads it; ask the listener first. After
  /// a `prepare` this means that the load failed, for example offline.
  needsDownload,

  /// The system has to ask the listener once;
  /// [SpeechWindowRecogniser.prepare] makes it ask.
  needsPermission,

  /// The listener refused the permission, or the device forbids it. Only the
  /// system settings can change that.
  permissionRefused,

  /// This device recognises speech by itself, but not this language.
  languageUnsupported,

  /// This device or system version has no recognition of its own.
  deviceUnsupported,

  /// Android only: a safeguard has ended listening on this device for good. Its
  /// recogniser did not read the book's audio, or the microphone was opened
  /// while it ran (design D6).
  microphoneRisk,
}

/// Which seconds of which file to recognise.
final class SpeechWindowRequest {
  /// Asks for the audio of [location] from [start] to [end].
  const SpeechWindowRequest({
    required this.location,
    required this.start,
    required this.end,
    required this.language,
    this.avoiding,
  });

  /// The window of [length] that ends at [position] in the file, cut off at
  /// the start of the file. Whether what is left is long enough is the
  /// caller's decision: compare [duration] with [shortestAutomatic].
  factory SpeechWindowRequest.before(
    Duration position, {
    required String location,
    required String language,
    Duration length = usualLength,
  }) {
    final end = position.isNegative ? Duration.zero : position;
    return SpeechWindowRequest(
      location: location,
      start: end > length ? end - length : Duration.zero,
      end: end,
      language: language,
    );
  }

  /// How much audio one recognition gets (design D2).
  static const usualLength = Duration(seconds: 15);

  /// With less audio than this nothing is started automatically (design D2).
  static const shortestAutomatic = Duration(seconds: 8);

  /// The audio file, exactly as the player gets it: a path, a `file:` URI, or
  /// the address of a linked file. Never log it: a path names the listener's
  /// own folders.
  final String location;

  /// Where the window begins, on the player's clock for this FILE (not for the
  /// chapter or the book). Playback speed plays no part.
  final Duration start;

  /// Where the window ends, on the same clock.
  final Duration end;

  /// BCP 47 language of the text, such as `en` or `en-GB`.
  final String language;

  /// The system's recogniser that has just failed on this window
  /// ([SpeechWindowFailed.system]): another one that is ready is used, and the
  /// same again only when there is none. Null on the first try.
  final String? avoiding;

  /// The same window for a second try, without the recogniser [system].
  SpeechWindowRequest again({String? avoiding}) => SpeechWindowRequest(
    location: location,
    start: start,
    end: end,
    language: language,
    avoiding: avoiding,
  );

  /// How long the window is.
  Duration get duration => end - start;

  @override
  String toString() => 'SpeechWindowRequest($start to $end, $language)';
}

/// One recognised word.
final class RecognisedWord {
  /// A word, with its times when the system gives them.
  const RecognisedWord(this.text, {this.startMs, this.endMs, this.confidence});

  /// As the system wrote it, with its punctuation. Never store, log or show
  /// it.
  final String text;

  /// When the word starts, in ms after [SpeechWindowRequest.start]; null when
  /// unknown.
  final int? startMs;

  /// When the word ends, in ms after [SpeechWindowRequest.start]; null when
  /// unknown.
  final int? endMs;

  /// How sure the system is, from 0 to 1; null when unknown.
  final double? confidence;

  /// Leaves the word out, so that it cannot reach a log by accident.
  @override
  String toString() => 'RecognisedWord($startMs to $endMs)';
}

/// What kind of audio a window was cut from: names and numbers of formats, to
/// explain a failure. Nothing in it tells which file it is.
final class SpeechAudioFacts {
  /// Names are kept only when they look like one ([formatName]).
  SpeechAudioFacts({
    String? kind,
    String? codec,
    this.sampleRate,
    this.channels,
    this.read,
    this.megabytes,
    this.minutes,
    this.opened,
    this.waited,
    this.cut,
    this.recognised,
  }) : kind = formatName(kind),
       codec = formatName(codec);

  /// The kind of file by its first bytes, such as `mp4` or `mp3`.
  final String? kind;

  /// The system's name of the coding, such as `aac` or `aach` (HE-AAC).
  final String? codec;

  /// Samples in a second.
  final int? sampleRate;

  /// How many channels.
  final int? channels;

  /// How much audio was read.
  final Duration? read;

  /// Size and length of the whole file, rounded to two digits: they tell a
  /// large file from a small one, and not which book it is.
  final int? megabytes;

  /// See [megabytes].
  final int? minutes;

  /// How long the system took to open the file.
  final Duration? opened;

  /// How long this request waited for an earlier one that was cancelled; null
  /// when none was in its way.
  final Duration? waited;

  /// How long the window took, with [opened].
  final Duration? cut;

  /// How long the recognition took after that.
  final Duration? recognised;

  static final _name = RegExp(r'^[A-Za-z0-9.-]{1,8}$');

  /// [value] when it can be the name of a format, else null.
  static String? formatName(Object? value) =>
      value is String && _name.hasMatch(value) ? value : null;
}

const _step = '(reserve|download|support|estimate|recognise|search|store) ';
const _cause = r'[\w.-]{1,80}( -?\d{1,20}( < [\w.-]{1,80} -?\d{1,20}){0,2})?';
final _technicalForm = RegExp('^($_step)?$_cause(; ($_step)?$_cause){0,2}\$');

/// [value] when it may go into a log or the list of last attempts: a fixed word
/// or a class name, or names of errors with their numbers (`SFSpeechErrorDomain
/// 1 < com.apple.x -7`), after the step they belong to (`reserve a 1; download
/// b 2`). Anything else could be a sentence, and only says that there was
/// something (`unclear`). Null stays null.
String? technicalCause(Object? value) => value == null
    ? null
    : value is String && _technicalForm.hasMatch(value)
    ? value
    : 'unclear';

/// How a recognition ended.
sealed class SpeechWindowResult {
  const SpeechWindowResult();
}

/// The window was recognised.
final class SpeechWindowWords extends SpeechWindowResult {
  /// The result with [words], in the order they were spoken.
  const SpeechWindowWords(this.words, {this.system, this.audio});

  /// Empty for silence and music.
  final List<RecognisedWord> words;

  /// The name of the system's recogniser that was used, when known.
  final String? system;

  /// The audio it was cut from, when known.
  final SpeechAudioFacts? audio;

  @override
  String toString() => 'SpeechWindowWords(${words.length})';
}

/// [SpeechWindowRecogniser.cancel] or a newer request ended it.
final class SpeechWindowCancelled extends SpeechWindowResult {
  /// The one value.
  const SpeechWindowCancelled();

  @override
  String toString() => 'SpeechWindowCancelled()';
}

/// Why there is no result.
enum SpeechWindowFailure {
  /// [SpeechWindowRecogniser.support] no longer answers `ready`; ask it why.
  notReady,

  /// The file is missing, only in the cloud, or access to it was removed.
  audioNotOnDevice,

  /// The file holds no audio that can be read for this window.
  audioUnreadable,

  /// The player's clock can be wrong in this file, so what was heard cannot be
  /// told from it: some MP3 files with a variable rate. It stays so for the
  /// file; trying again does not help. No recognition ran.
  clockUncertain,

  /// Android only: an app began to record while the recognition ran, and most
  /// likely another one, so it was stopped (design D6).
  otherRecording,

  /// Android only: the recogniser had not begun to read the audio within 3
  /// seconds, so it was stopped (design D6). A slow start is the usual reason,
  /// and another try can work. It is left to the listener: a microphone that
  /// Android does not report could be open for as long again.
  notStarted,

  /// The system's recognition failed.
  failed,
}

/// Nothing was recognised.
final class SpeechWindowFailed extends SpeechWindowResult {
  /// No result because of [reason].
  const SpeechWindowFailed(this.reason, {this.cause, this.system, this.audio});

  /// Why.
  final SpeechWindowFailure reason;

  /// The technical cause, for the log: a fixed word, or names and codes of
  /// system errors such as `SFSpeechErrorDomain 1`. Never a text the system
  /// wrote, which could quote what was heard. Not for the listener.
  final String? cause;

  /// The name of the system's recogniser that was used, when known.
  final String? system;

  /// The audio, as far as the file was read.
  final SpeechAudioFacts? audio;

  @override
  String toString() =>
      'SpeechWindowFailed(${[reason.name, ?cause, ?system].join(', ')})';
}

/// What speaks against extra work right now.
final class DeviceLoad {
  /// The device's state.
  const DeviceLoad({this.lowPower = false, this.hot = false});

  /// The listener's low power mode is on.
  final bool lowPower;

  /// The system says that the device is hot.
  final bool hot;

  @override
  bool operator ==(Object other) =>
      other is DeviceLoad && other.lowPower == lowPower && other.hot == hot;

  @override
  int get hashCode => Object.hash(lowPower, hot);

  @override
  String toString() => 'DeviceLoad(lowPower: $lowPower, hot: $hot)';
}

/// The device's own speech recognition, for one short window of an audiobook
/// file at a time.
///
/// It never uses the microphone or a server, never touches playback, and keeps
/// neither the audio nor the words. No call throws: what goes wrong is one of
/// the answers. It has no time limit of its own; the caller sets one and calls
/// [cancel].
abstract interface class SpeechWindowRecogniser {
  /// What is possible for [language] (BCP 47). Asks the listener nothing and
  /// loads nothing.
  Future<SpeechSupport> support(String language);

  /// Makes [language] ready: lets the system ask for its permission, then load
  /// the language data. Call it only after the listener agreed to both. On
  /// Android one call does ONE of the two, and it asks its question about the
  /// microphone only with [mayAskForMicrophone]: nobody but the switch in
  /// Settings sets that, after Golpo's own explanation (design D6). Answers what is possible afterwards; anything but [SpeechSupport.ready]
  /// says what is still missing.
  ///
  /// The system limits the languages of an app. When that is reached, one that
  /// is not in [languagesInUse] (those of all linked texts) is given back.
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  });

  /// Recognises one window. A request that is still running is cancelled
  /// first, so at most one runs.
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request);

  /// Ends the running [recognise], whose future completes with
  /// [SpeechWindowCancelled] at once; an answer that still comes is dropped.
  /// Harmless when nothing runs. A running [prepare] goes on.
  Future<void> cancel();

  /// Low power mode and heat, read now.
  Future<DeviceLoad> load();
}

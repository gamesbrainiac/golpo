/// The abstraction over the platform audio player that the engine drives.
///
/// The real implementation (just_audio, in `app/lib/platform/audio/`) and the
/// fake in `testing.dart` both honour the contract documented here; the
/// shared contract suite is `audioBackendContract` in
/// `package:golpo_core/playback/contract_testing.dart`.
library;

/// One audio file to play: an absolute file path or a URI with a scheme.
final class BackendSource {
  /// Creates a source for [location].
  const BackendSource(this.location);

  /// Absolute path (`/books/a/1.mp3`) or URI (`https://...`, `file:///...`).
  final String location;

  @override
  bool operator ==(Object other) =>
      other is BackendSource && other.location == location;

  @override
  int get hashCode => location.hashCode;

  @override
  String toString() => 'BackendSource($location)';
}

/// How far a backend is from producing sound.
enum BackendPhase {
  /// Nothing is loaded.
  idle,

  /// A source list is being opened.
  loading,

  /// Loaded but waiting for data (network, slow disk, a seek in progress).
  buffering,

  /// Loaded and able to play the current file.
  ready,

  /// The end of the last file was reached.
  completed,

  /// The current file cannot be played (see [AudioBackend.errors]). The
  /// sources stay loaded, so a seek to any file is allowed and tries again.
  failed,
}

/// The backend's phase together with the intent to play.
final class BackendStatus {
  /// Creates a status.
  const BackendStatus(this.phase, {this.playing = false});

  /// Nothing loaded, not playing.
  static const idle = BackendStatus(BackendPhase.idle);

  /// Where the backend is.
  final BackendPhase phase;

  /// Whether play was requested and not undone. It may be true while
  /// [phase] is `loading` or `buffering` (sound starts when data arrives).
  /// It is always false in `idle`, `completed` and `failed`.
  final bool playing;

  /// Whether sound is actually being produced.
  bool get isSounding => playing && phase == BackendPhase.ready;

  @override
  bool operator ==(Object other) =>
      other is BackendStatus &&
      other.phase == phase &&
      other.playing == playing;

  @override
  int get hashCode => Object.hash(phase, playing);

  @override
  String toString() => 'BackendStatus(${phase.name}, playing: $playing)';
}

/// The decoded duration of one file, as the player reports it. It can differ
/// from the stored metadata; the timeline corrects itself from these.
final class FileDuration {
  /// Creates a report for the file at [index].
  const FileDuration(this.index, this.duration);

  /// Zero-based index in the loaded source list.
  final int index;

  /// The decoded length of the file.
  final Duration duration;

  @override
  bool operator ==(Object other) =>
      other is FileDuration &&
      other.index == index &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(index, duration);

  @override
  String toString() => 'FileDuration($index, $duration)';
}

/// What kind of failure a backend reports.
enum BackendErrorKind {
  /// The file does not exist or cannot be opened.
  fileMissing,

  /// The file exists but cannot be decoded.
  decode,

  /// Playback was interrupted by the system (audio focus lost, route gone).
  interrupted,

  /// Anything else.
  unknown,
}

/// A typed failure event from the backend.
final class BackendError {
  /// Creates an error of [kind], optionally tied to the file at [fileIndex].
  const BackendError(this.kind, {this.fileIndex, this.message});

  /// What went wrong.
  final BackendErrorKind kind;

  /// The affected file, or null when the error is not about one file.
  final int? fileIndex;

  /// Detail for logs, never shown to the user.
  final String? message;

  @override
  bool operator ==(Object other) =>
      other is BackendError &&
      other.kind == kind &&
      other.fileIndex == fileIndex &&
      other.message == message;

  @override
  int get hashCode => Object.hash(kind, fileIndex, message);

  @override
  String toString() => 'BackendError(${kind.name}, file: $fileIndex, $message)';
}

/// A minimal player over an ordered list of files that plays them back to
/// back without a gap.
///
/// General rules:
///
/// - Positions are always within the current file; mapping to the book
///   timeline is the engine's job.
/// - Media failures never throw from a method. They arrive on [errors] and
///   move [status] to `failed`. Methods throw only for misuse: [StateError]
///   when called before [load] (where stated) or after [dispose], and
///   [RangeError] or [ArgumentError] for bad arguments.
/// - Every stream is a broadcast stream that does not replay: subscribe
///   before the call whose events you need, or read the current-value
///   getters. A stream only emits real changes (no repeated equal values),
///   except where stated. Implementations may deliver events asynchronously;
///   the fake delivers them synchronously.
/// - A returned future completes when the request has taken effect on this
///   object's state (the getters and streams reflect it), not when sound
///   has been heard. `play` therefore completes once [status] is playing.
abstract interface class AudioBackend {
  /// The current status; [BackendStatus.idle] before [load].
  BackendStatus get status;

  /// Emits whenever [status] changes.
  Stream<BackendStatus> get statuses;

  /// The position inside the current file, as accurate as the platform
  /// allows at the time of the call. Zero when nothing is loaded.
  Duration get position;

  /// Emits the position about every 200 ms while sound is produced, and once
  /// after every [load] and [seek]. Not repeated while paused.
  Stream<Duration> get positions;

  /// The index of the current file; 0 when nothing is loaded.
  int get currentIndex;

  /// Emits when the current file changes (a hand-over at a file's end, or a
  /// [seek] to another file) and once when a [load] finishes, even when the
  /// index equals the previous one.
  Stream<int> get currentIndexes;

  /// Emits the decoded duration of a file when it becomes known and again if
  /// it is corrected. A backend reports at least the current file; the fake
  /// reports every file at load.
  Stream<FileDuration> get durations;

  /// Emits typed failures (see [BackendErrorKind]).
  Stream<BackendError> get errors;

  /// The largest volume [setVolume] accepts: 1.0 normally, more where a boost
  /// is supported (Android). Constant for the life of the backend.
  double get maxVolume;

  /// Replaces whatever is loaded with [sources] and opens the file at
  /// [index] at [position] (clamped into that file once its duration is
  /// known).
  ///
  /// The new list starts paused (`playing` false); speed and volume set
  /// earlier are kept. Status goes `loading`, then `ready`, or `failed` when
  /// the first file cannot be opened (reported on [errors], the future still
  /// completes normally). Completes when the first file is ready or failed.
  /// A second call while one is pending supersedes it; the first future
  /// still completes. Throws [ArgumentError] for an empty list and
  /// [RangeError] for an [index] outside it.
  Future<void> load(
    List<BackendSource> sources, {
    int index = 0,
    Duration position = Duration.zero,
  });

  /// Starts or resumes sound. Idempotent. Throws [StateError] before [load].
  /// A no-op in `completed` (seek first) and `failed` (seek to retry).
  Future<void> play();

  /// Stops sound, keeping the position. Idempotent. Before [load] it does
  /// nothing.
  Future<void> pause();

  /// Moves to [position] in the file at [index]. The offset is clamped into
  /// the file (0 to its duration); an [index] outside the list throws
  /// [RangeError]. Allowed while playing, paused, `completed` and `failed`:
  /// in `completed` and `failed` it goes back to `ready` (paused) unless the
  /// target file fails again, otherwise the play intent is kept. Emits
  /// [currentIndexes] when the file changes and [positions] once. Throws
  /// [StateError] before [load].
  Future<void> seek(int index, Duration position);

  /// Sets the playback rate with natural pitch. [speed] must be greater than
  /// zero ([ArgumentError] otherwise); the engine keeps it in 0.5 to 4.0.
  /// Allowed before [load] and kept across loads. Applies to the position
  /// already played at the old rate: nothing jumps.
  Future<void> setSpeed(double speed);

  /// Sets the output gain, from 0 to [maxVolume] ([ArgumentError] outside).
  /// Used for fade-out and boost. Allowed before [load], kept across loads.
  Future<void> setVolume(double volume);

  /// Unloads the sources and returns to `idle` (position 0, index 0). Speed
  /// and volume are kept. Idempotent.
  Future<void> stop();

  /// Releases the platform player and closes every stream. Idempotent. Any
  /// other call afterwards throws [StateError].
  Future<void> dispose();
}

/// An [AudioBackend] whose loaded list can change while it plays, so a book
/// still downloading grows without a gap and a book whose files moved (a
/// finished download handed to the library) switches location without a
/// restart. Optional: the engine checks for it and otherwise reloads the
/// list (a short gap) when nothing is playing, at the end of the loaded
/// files, or at once for a move.
///
/// The shared contract suite is `updatableAudioBackendContract` in
/// `package:golpo_core/playback/contract_testing.dart`.
abstract interface class UpdatableAudioBackend implements AudioBackend {
  /// Replaces the loaded list with [sources], which is at least as long
  /// ([ArgumentError] otherwise), without interrupting playback:
  ///
  /// - Entries after the old end are appended; playing on from the old last
  ///   file hands over to them without a gap, as within one list.
  /// - Other entries take their new location. The current file keeps
  ///   playing from where it was opened; its new location is used the next
  ///   time it is opened (a seek into it or a hand-over).
  /// - Index, position, status and the play intent do not change; in
  ///   `completed` the backend stays completed (seek to continue).
  ///   [durations] emits the files whose decoded length is new or changed.
  ///
  /// Throws [StateError] before [load].
  Future<void> updateSources(List<BackendSource> sources);
}

/// An [AudioBackend] whose position can change without a call on it: somebody
/// moved the playback on the receiver itself, or the sound went to another
/// output that stands a little earlier. Optional: the engine checks for it.
/// Without this signal a position that goes back is taken for a late tick.
abstract interface class ExternallyMovedBackend implements AudioBackend {
  /// Emits when [position] or [currentIndex] changed that way, before the
  /// status and position events of the same change. A broadcast stream.
  Stream<void> get externalMoves;
}

import 'package:golpo_core/golpo_core.dart';

/// The one-line explanation of [error], shown by the mini player and the
/// full-screen player.
String playbackErrorText(PlaybackError error) {
  // The download the book played from stopped: say why, not "missing file".
  final stop = error.downloadStop;
  if (stop != null) return DownloadPlaybackStrings.forStop(stop);
  final file = error.fileName == null ? '' : ' (${error.fileName})';
  return switch (error.kind) {
    PlaybackErrorKind.unknownBook => 'This book is no longer in the library.',
    PlaybackErrorKind.noFiles => 'This book has no audio files.',
    PlaybackErrorKind.missingFiles => 'A file of this book is missing$file.',
    PlaybackErrorKind.notDownloaded =>
      'A file of this book is not downloaded$file. Download it in the '
          'Files app.',
    PlaybackErrorKind.fileMissing => 'A file of this book is missing$file.',
    PlaybackErrorKind.decode => 'A file of this book cannot be played$file.',
    PlaybackErrorKind.interrupted => 'Playback was interrupted.',
    PlaybackErrorKind.unknown => 'Playback stopped because of an error.',
  };
}

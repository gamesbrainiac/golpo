import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The method channel `GolpoApplication` answers on every engine (Android
/// only; registered through the golpo_engine_hook plugin, PLY-604).
const systemNoticesChannelName = 'me.nafiulis.golpo/notices';

/// The title of the notice for a play press that found nothing to resume.
const nothingToResumeTitle = 'Nothing to resume';

/// The text of that notice.
const nothingToResumeText =
    'The book in the media controls is no longer in Golpo, or it is '
    'finished. Open Golpo to choose a book.';

/// What the media service needs from the app's process on Android when it
/// started the process without an activity (PLY-604).
///
/// - [startedWithoutActivity]: whether no activity was created in this
///   process, which means the media service woke a killed app (a play press
///   on the notification or the system's resume card, a headset button, or
///   the system UI asking for media to resume). Then the media session is
///   connected even when there is no book to restore, so the press reaches
///   the handler instead of waiting forever.
/// - [nothingToResume]: shows a plain notification that opens Golpo, for a
///   press from the resume card whose book is gone. Android gives an app no
///   way to remove the system's resume card; this makes the failed press
///   visible.
///
/// Off Android every method answers false or does nothing, without touching
/// the channel. Failures are logged, never thrown.
class SystemNotices {
  /// Creates the adapter. [android] defaults to the real platform (not
  /// `defaultTargetPlatform`, which is Android in host widget tests, where
  /// there is no channel); [channel] is a seam for tests.
  SystemNotices({bool? android, MethodChannel? channel})
    : _android = android ?? (!kIsWeb && Platform.isAndroid),
      _channel = channel ?? const MethodChannel(systemNoticesChannelName);

  final bool _android;
  final MethodChannel _channel;

  /// Whether the process was started without an activity (false off
  /// Android or when the channel fails).
  Future<bool> startedWithoutActivity() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('startedWithoutActivity') ??
          false;
    } on Object catch (error) {
      debugPrint('Could not tell how the app started: $error');
      return false;
    }
  }

  /// A `content:` URI for the artwork file [artwork] (a stored cover or the
  /// default artwork) that the system UI may read, for the resume card;
  /// [artwork] itself when it is not a `file:` URI, and null when the file
  /// cannot be shared (or off Android).
  Future<Uri?> shareArtwork(Uri artwork) async {
    if (!_android) return null;
    if (artwork.scheme != 'file') return artwork;
    try {
      final shared = await _channel.invokeMethod<String>('shareArtwork', {
        'path': artwork.toFilePath(),
      });
      return shared == null ? null : Uri.parse(shared);
    } on Object catch (error) {
      debugPrint('Could not share the artwork: $error');
      return null;
    }
  }

  /// Shows the "Nothing to resume" notice.
  Future<void> nothingToResume() async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<bool>('nothingToResume', {
        'title': nothingToResumeTitle,
        'text': nothingToResumeText,
      });
    } on Object catch (error) {
      debugPrint('Could not show the nothing-to-resume notice: $error');
    }
  }
}

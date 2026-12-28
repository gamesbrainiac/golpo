/// The words of the Downloads tab. Plugin- and book-supplied text (titles,
/// source names) is never put through these as markup: callers pass it to a
/// plain `Text` after [DownloadsText.clip].
library;

import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_policy.dart';
import 'package:golpo_core/golpo_core.dart';

abstract final class DownloadsText {
  static const screenTitle = 'Downloads';

  /// The hint shown when the system blocks notifications, and its link.
  static const notificationsOff = 'Notifications are off.';
  static const notificationsOffLink = 'Open system settings';

  // Section headings, in screen order.
  static const pendingHeading = 'Waiting for confirmation';
  static const activeHeading = 'Active';
  static const waitingHeading = 'Waiting';
  static const attentionHeading = 'Needs attention';
  static const finishedHeading = 'Finished';

  /// The headings in screen order.
  static const sectionHeadings = [
    pendingHeading,
    activeHeading,
    waitingHeading,
    attentionHeading,
    finishedHeading,
  ];

  // Empty state.
  static const emptyTitle = 'No downloads yet';
  static const emptyMessage =
      'Find a book in Search and choose Download. It will show up here.';
  static const emptyAction = 'Go to Search';

  // State words.
  static const downloading = 'Downloading';
  static const paused = 'Paused';
  static const needsAttention = 'Needs attention';
  static const addedToLibrary = 'Added to library';
  static const waitingInLine = 'Waiting in line';
  static const calculating = 'Calculating';

  // Control words (the visible text; the spoken label adds the title).
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const cancel = 'Cancel';
  static const retry = 'Retry';
  static const downloadNowOnCellular = 'Download now on cellular';
  static const openInLibrary = 'Open in library';
  static const play = 'Play';

  /// Shown when Play could not start the book.
  static const playFailed =
      'This download cannot be played yet. Try again in a moment.';
  static const removeFromList = 'Remove from list';

  // Fix actions of a needs-attention row.
  static const signIn = 'Sign in';
  static const remove = 'Remove';

  // Pending acquisitions (task SRD-334): a spend whose answer is not known
  // yet. Nothing here asks for a second spend.
  static const checkAgain = 'Check again';
  static const dismiss = 'Dismiss';
  static const downloadNow = 'Download now';

  /// What a pending row says, by status, for plugin [plugin].
  static String pendingStatus(PendingStatus status, String plugin) {
    final name = clip(plain(plugin));
    return switch (status) {
      PendingStatus.waiting => 'Waiting for $name to confirm',
      PendingStatus.stillWaiting =>
        '$name has not confirmed yet. Nothing will be spent again.',
      PendingStatus.offline =>
        'You are offline. Golpo will check again when you are back online.',
      PendingStatus.signInRequired =>
        'Sign in to $name to finish checking this title.',
      PendingStatus.unreachable =>
        'Could not reach $name. Golpo will try again.',
      PendingStatus.notOwned =>
        '$name says this title is not on your account. Check your credit '
            'with $name. Nothing will be spent again.',
      PendingStatus.pluginRemoved =>
        '$name was removed, so this cannot be checked. Reinstall it to '
            'check again, or dismiss.',
      PendingStatus.adding => 'Confirmed. Adding to downloads.',
      PendingStatus.downloadWillRetry =>
        'This book is available. The download will retry.',
      PendingStatus.rejected => DownloadStartStrings.rejected,
    };
  }

  /// A check by hand that was made too soon after the last one.
  static const checkedJustNow = 'Checked a moment ago. Try again shortly.';

  /// "Dracula dismissed".
  static String dismissed(String title) => '$title dismissed';

  /// "Sign in to continue Dracula".
  static String signInLabel(String title) => 'Sign in to continue $title';

  /// "Manage storage for Dracula".
  static String manageStorageLabel(String title) => 'Manage storage for $title';

  /// The action beside "Manage storage" that reads free space again.
  static const tryAgain = 'Try again';

  /// "Try again for Dracula".
  static String tryAgainLabel(String title) => 'Try again for $title';

  // Remove confirmation.
  static const keepEntry = 'Keep';
  static String removeTitle(String title) => 'Remove $title?';
  static const removeBody =
      'It will be taken off the list and the part already downloaded will '
      'be deleted.';

  /// "Dracula removed".
  static String removed(String title) => '$title removed';

  /// What a sign-in did, spoken once: "3 downloads resumed".
  static String resumedAfterSignIn(int n) => switch (n) {
    0 => 'Signed in. No downloads were waiting.',
    1 => '1 download resumed',
    _ => '$n downloads resumed',
  };

  // Cancel confirmation.
  static const keepDownloading = 'Keep downloading';
  static const cancelDownload = 'Cancel download';
  static String cancelTitle(String title) => 'Cancel $title?';
  static const cancelBody = 'The part already downloaded will be deleted.';

  /// A cancel that came while the finished book was being added to the
  /// library: nothing is undone (owner decision 2026-12-22). Shown for the
  /// manager's `ControlAlreadyFinished` outcome.
  static const alreadyFinished =
      'This download had already finished. The book stays in your library.';

  // Companion texts ("Text for <book>").
  static const checkingText = 'Checking the text';
  static const addingText = 'Adding the text to your book';
  static const textLinked = 'Text linked to your book';
  static const openBook = 'Open book';
  static const sizeUnknown = 'size unknown';

  /// "EPUB, size unknown" / "EPUB, 1.1 MB": the line under a text's title.
  static String textDetail(String? format, int totalBytes) =>
      [?format, totalBytes > 0 ? size(totalBytes) : sizeUnknown].join(', ');

  /// "120 KB so far" for a transfer whose size is not known.
  static String soFar(int bytes) => '${size(bytes)} so far';

  static final _unit = RegExp(r'(\d(?:[\d.,]*\d)?) (B|KB|MB|GB)\b');

  /// [text] with its sizes spelled out for speech: "12 GB free" reads "12
  /// gigabytes free", "1 B" reads "1 byte" (a screen reader says "GB" as
  /// letters). The visible text keeps the short units.
  static String spoken(String text) => text.replaceAllMapped(_unit, (m) {
    final n = m[1]!;
    final word = switch (m[2]!) {
      'GB' => 'gigabyte',
      'MB' => 'megabyte',
      'KB' => 'kilobyte',
      _ => 'byte',
    };
    return '$n $word${n == '1' ? '' : 's'}';
  });

  /// [parts] as sentences read one after the other: each but the last ends
  /// with a full stop (not doubled when it has one already).
  static String sentences(List<String> parts) => [
    for (final (i, p) in parts.indexed)
      i == parts.length - 1 || p.endsWith('.') ? p : '$p.',
  ].join(' ');

  /// "Pause Dracula".
  static String label(String action, String title) => '$action $title';

  /// The sentence of a needs-attention code the host knows.
  static const _attention = <String, String>{
    'verify-failed':
        'The file did not match what the source promised, so it was not kept.',
    'verify-io-error': 'The file could not be read to check it.',
    'decrypt-failed': 'The file could not be unlocked.',
    'unsupported-format': 'This book is in an audio format Golpo cannot play.',
    'decrypt-io-error':
        'The file could not be read or written while it was '
        'being unlocked.',
    'storage-full':
        'There is not enough storage left. Free some space, then '
        'retry.',
    'low-storage':
        'There is not enough storage left. Free some space, then '
        'retry.',
    'server-error': 'The source had a problem. Try again later.',
    'link-rejected': 'The source refused the download link.',
    'not-found': 'The source no longer has this file.',
    'unsafe-link': 'The download link was blocked because it was not safe.',
    'too-much-data': 'The source sent more data than it promised.',
    // An engine failure that is not the network's (SRD-316): never
    // worded as a lost connection.
    'transfer-failed':
        'The download stopped because of a problem in Golpo. '
        'Try again.',
    'file-failed': 'A file of this book could not be downloaded.',
    'descriptor-unavailable':
        'The source did not give a download link. Try again.',
    'descriptor-changed':
        'The source changed this book while it was '
        'downloading.',
    'handoff-failed': 'The book could not be added to your library.',
    'handoff-conflict':
        'Your library already has a different book in its place, so this '
        'one was not added.',
    'library-storage-full':
        'There is not enough storage left to add the book to your library. '
        'Free some space, then retry.',
    'handoff-duplicate':
        'This book is already in your library, so it was not added again.',
    'network': 'The connection was lost. Try again.',
    'text-book-gone':
        'The audiobook this text was for is no longer in '
        'your library.',
    'text-drm': 'This text is protected and cannot be opened.',
    'text-unsupported': 'This text is not an EPUB, MOBI or plain text file.',
    'text-too-large': 'This text is too large to open.',
    'text-unsafe': 'This text file looks unsafe, so it was not kept.',
    'text-unreadable': 'This text file is damaged or empty.',
    'verify-stopped': 'The check of the file was interrupted. Try again.',
    'decrypt-stopped': 'Unlocking the file was interrupted. Try again.',
    'refresh-failed': 'The download link could not be renewed. Try again.',
    'refresh-limit': 'The download link could not be renewed. Try again.',
    'invalid-descriptor':
        'The source changed this book while it was '
        'downloading.',
    'auth-required': 'Sign in to the source to continue.',
    'not-entitled': 'You no longer have access to this title.',
    // A plugin without an account (add-librivox-debrid task 2.3). Task 2.8
    // draws the "Plugin settings" button; the not-entitled sentence names
    // the plugin there.
    'plugin-settings-auth-required': PluginSettingsFixStrings.checkSettings,
    'plugin-settings-not-entitled':
        'This plugin could not prepare this download. Its activity log says '
        'why.',
    'plugin-settings-network': PluginSettingsFixStrings.networkAttention,
    // A preparing download that waited past the cap (design D15).
    prepareTooLongReason: DownloadStartStrings.takingLonger,
  };

  /// What went wrong: a sentence for [item]'s code; codes the app does not
  /// know (or none) get the generic sentence, never the raw code.
  static String attention(DownloadItem item) =>
      attentionFor(item.entry.stateReason ?? item.errorCode) ??
      _genericAttention;

  /// The sentence of a needs-attention or hand-off [code], or null when the
  /// app has none (the row then shows the generic sentence).
  static String? attentionFor(String? code) =>
      _attention[code] ??
      (code != null && code.startsWith(_mismatchPrefix)
          ? _attention['verify-failed']
          : null);

  /// A hash mismatch carries its discard count: `verify-mismatch:2`.
  static const _mismatchPrefix = 'verify-mismatch:';

  /// Control characters, bidi marks and overrides, and bidi isolates.
  static final _unsafe = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u061C\u200E\u200F'
    r'\u202A-\u202E\u2066-\u2069]',
  );

  /// [text] as one plain line: line breaks and tabs become spaces, other
  /// control characters and bidi overrides are removed.
  static String plain(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').replaceAll(_unsafe, '').trim();

  /// "LibriVox says: ..." for a plugin-supplied failure [message], or null
  /// when nothing is left of it. The message is untrusted: it is cleaned of
  /// control and bidi characters, cut to
  /// [DownloadsPolicy.maxPluginMessageChars] and attributed to [pluginName];
  /// callers show it in a plain `Text`, never as markup or a link.
  static String? pluginMessage(String pluginName, String? message) {
    if (message == null) return null;
    final cleaned = plain(message);
    if (cleaned.isEmpty) return null;
    final name = clip(plain(pluginName));
    return '$name says: ${_cut(cleaned, DownloadsPolicy.maxPluginMessageChars)}';
  }

  static const _genericAttention =
      'Something went wrong with this download. Try again.';

  /// Why an entry waits.
  static String waiting(DownloadEntry entry) {
    if (entry.state == DownloadEntryState.queued) return waitingInLine;
    return switch (WaitingReason.fromCode(entry.stateReason)) {
      WaitingReason.wifi => 'Waiting for Wi-Fi',
      WaitingReason.network => 'Waiting for network',
      WaitingReason.storage => 'Not enough storage',
      null => waitingInLine,
    };
  }

  /// The footer, one sentence: "500 MB in progress, 4 GB downloaded, 12 GB
  /// free". Unknown free space says so instead of "0 B".
  static String storageSummary(DownloadStorageSummary s) {
    final free = s.freeBytes == null
        ? 'free space unknown'
        : '${formatDownloadBytes(s.freeBytes!)} free';
    return '${formatDownloadBytes(s.inProgressBytes)} in progress, '
        '${formatDownloadBytes(s.downloadedBytes)} downloaded, $free';
  }

  /// The footer's link to the library storage view.
  static const manageDownloadedBooks = 'Manage downloaded books';

  /// "126 MB of 300 MB".
  static String bytesOf(int done, int total) =>
      '${size(done)} of ${size(total)}';

  /// "126 MB", "1.5 GB", "12.5 MB", "800 KB" (decimal units).
  static String size(int bytes) {
    const kb = 1000;
    const mb = DownloadsPolicy.bytesPerMegabyte;
    const gb = 1000 * mb;
    String trim(double v) => v >= 100
        ? v.round().toString()
        : v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    if (bytes >= gb) return '${trim(bytes / gb)} GB';
    if (bytes >= mb) return '${trim(bytes / mb)} MB';
    return '${(bytes / kb).ceil()} KB';
  }

  /// "12 min left", "1 h 5 min left", "Less than a minute left".
  static String timeLeft(Duration d) {
    final minutes = (d.inSeconds / 60).ceil();
    if (minutes < 1) return 'Less than a minute left';
    if (minutes < 60) return '$minutes min left';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '$h h left' : '$h h $m min left';
  }

  /// "12 minutes left", "1 hour 5 minutes left", spelled out for speech.
  static String timeLeftSpoken(Duration d) {
    final minutes = (d.inSeconds / 60).ceil();
    String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
    if (minutes < 1) return 'less than a minute left';
    if (minutes < 60) return '${unit(minutes, 'minute')} left';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0
        ? '${unit(h, 'hour')} left'
        : '${unit(h, 'hour')} ${unit(m, 'minute')} left';
  }

  /// [text] cut to [DownloadsPolicy.maxTextChars] characters with an
  /// ellipsis (by code point, so no character is split).
  static String clip(String text) => _cut(text, DownloadsPolicy.maxTextChars);

  static String _cut(String text, int limit) {
    final runes = text.runes;
    if (runes.length <= limit) return text;
    return '${String.fromCharCodes(runes.take(limit - 1)).trimRight()}…';
  }
}

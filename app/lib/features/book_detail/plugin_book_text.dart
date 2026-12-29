/// The words of the plugin-result book detail screen. Plugin-supplied text
/// is never put through these: it is shown as plain [Text] by the screen.
library;

import 'package:golpo_core/golpo_core.dart';

/// How long a store or plugin asked to wait before "Try again" (a failed
/// details load or a refused spend), or null when it asked nothing or its
/// answer was not believable ([saneRetryAfterSeconds]).
int? pluginBookWait(AcquisitionState s) => switch (s) {
  AcquisitionFailed(:final failure)
      when failure.reason == AcquisitionFailureReason.rateLimited =>
    saneRetryAfterSeconds(failure.retryAfterSeconds),
  AcquisitionRefused(:final retryAfterSeconds) => saneRetryAfterSeconds(
    retryAfterSeconds,
  ),
  _ => null,
};

abstract final class PluginBookText {
  static const back = 'Back';
  static const loading = 'Loading details';
  static const tryAgain = 'Try again';
  static const cancel = 'Cancel';
  static const showAllChapters = 'Show all chapters';
  static const showFewerChapters = 'Show fewer chapters';
  static const chaptersHeading = 'Chapters';
  static const descriptionHeading = 'Description';
  static const checking = 'Checking';
  static const detailsLoaded = 'Details loaded';
  static const addedToDownloads = 'Added to downloads';
  static const spendCompleted = 'Credit used. This book is available.';
  static const entitledMessage = 'This book is available.';

  /// Chapters shown before "Show all chapters".
  static const chaptersShown = 10;

  /// "Mock Store: Could not reach the plugin. Try again."
  static String failure(String pluginName, String message) =>
      '$pluginName: $message';

  /// "Narrated by Alex Clarke".
  static String narrators(List<String> names) =>
      'Narrated by ${names.join(', ')}';

  /// "By Bram Stoker".
  static String authors(List<String> names) => names.join(', ');

  /// "Cover of Dracula": the screen reader label of the cover image.
  static String coverLabel(String title) => 'Cover of $title';

  /// "Sign in to Mock Store".
  static String signInTo(String pluginName) => 'Sign in to $pluginName';

  /// "Chapters (24)".
  static String chaptersTitle(int count) => '$chaptersHeading ($count)';

  /// "Size 120 MB".
  static String size(String formatted) => 'Size $formatted';

  /// "Updated just now", "Updated 5 minutes ago", else "Updated today".
  static String updated(Duration age, String day) {
    if (age.inSeconds < 60) return 'Updated just now';
    if (age.inMinutes < 60) {
      final m = age.inMinutes;
      return 'Updated $m ${m == 1 ? 'minute' : 'minutes'} ago';
    }
    return 'Updated $day';
  }

  /// "Chapter 3 of the list, 12 min".
  static String chapterLine(String title, String? duration) =>
      duration == null ? title : '$title, $duration';
}

/// The words of the plugin-result book detail screen. Plugin-supplied text
/// is never put through these: it is shown as plain [Text] by the screen.
library;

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
  static const spendCompleted =
      'Credit used. This title is yours. You can download it.';
  static const entitledMessage = 'This title is yours. You can download it.';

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

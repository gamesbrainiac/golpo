/// What the download queue's progress surfaces have in common (task 3.32 of
/// add-search-and-downloads): the Android notification
/// (`AndroidProgressNotificationBridge`) and the iOS Live Activity
/// (`LiveActivityBridge`). The queue never knows which one it feeds: the app
/// starts the one its platform has, from the same place, and tells it about
/// the app's lifecycle.
library;

/// A surface that follows the download queue on its own.
abstract interface class DownloadProgressSurface {
  /// Starts following the queue.
  void start();

  /// The app is in the foreground (again).
  Future<void> foregrounded();

  /// The app left the foreground: a surface that may only change at file
  /// boundaries then does so.
  void backgrounded();

  /// Stops following the queue. What the surface shows stays with the
  /// transfers.
  Future<void> dispose();
}

import Flutter
import Foundation

/// The download Live Activity's channel (add-search-and-downloads task 3.32),
/// answered by [DownloadActivityController]. Channel `golpo/live_activity`:
///
/// - `availability()`: `available`, `disabled` (the user turned Live
///   Activities off for Golpo, or this device has none) or `unsupported` (the
///   widget extension is not in the app).
/// - `start(state)`: true when an activity is shown; one from before the app
///   was relaunched is taken over, never doubled.
/// - `update(state)`: `updated`, `gone` or `dismissed`
///   ([LiveActivityUpdateResult]).
/// - `end({state})`: ends the activity, after showing `state` for a few
///   seconds when it is given. Answers null.
///
/// `state` is `{title, phase, bytesDone, totalBytes, secondsLeft, queued}`;
/// [LiveActivityCall] reads nothing else, and the title is filtered again.
/// A message that cannot be read is answered with the error `invalid` and a
/// fixed text, never the value. When to call what is decided in Dart
/// (`live_activity_channel.dart`); a failing call there is only logged, so a
/// download never waits for the activity.
enum LiveActivityChannel {
  static let name = "golpo/live_activity"

  static func register(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: name, binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        // Method channel handlers run on the main thread.
        MainActor.assumeIsolated { handle(call, result) }
      }
  }

  @MainActor
  private static func handle(_ call: FlutterMethodCall, _ result: FlutterResult) {
    let controller = DownloadActivityController.shared
    guard let message = LiveActivityCall.parse(method: call.method, arguments: call.arguments)
    else {
      let known = ["availability", "start", "update", "end"].contains(call.method)
      result(
        known
          ? FlutterError(code: "invalid", message: "state unreadable", details: nil)
          : FlutterMethodNotImplemented)
      return
    }
    switch message {
    case .availability:
      result(controller.availability.wire)
    case .start(let state):
      result(controller.start(state))
    case .update(let state):
      result(controller.update(state).wire)
    case .end(let last):
      controller.end(last)
      result(nil)
    }
  }
}

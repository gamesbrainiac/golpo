import Foundation

/// What `update` answers Dart (channel `golpo/live_activity`).
enum LiveActivityUpdateResult: Equatable {
  /// An activity runs and shows the new state.
  case updated
  /// None runs: never started, or the system ended it (its 8 hour limit or
  /// its update budget). Dart asks for a new one when the app is in front.
  case gone
  /// The user swiped it away. Dart does not ask again for the same queue run.
  case dismissed

  var wire: String {
    switch self {
    case .updated: return "updated"
    case .gone: return "gone"
    case .dismissed: return "dismissed"
    }
  }
}

/// One message of the `golpo/live_activity` channel, read from what Dart sent
/// (add-search-and-downloads task 3.32). Foundation only, so
/// `make test-ios-rules` runs it on the Mac.
///
/// Only the fields of `DownloadActivityState` are ever read, and its title
/// is filtered again there: whatever else the map holds (an address, a
/// provider key, a token, a path) is dropped here and never reaches the lock
/// screen.
enum LiveActivityCall: Equatable {
  case availability
  case start(DownloadActivityState)
  case update(DownloadActivityState)
  /// With a state, the lock screen shows it for a few seconds before the end.
  case end(DownloadActivityState?)
  /// Dart listens for button commands from now on and takes the ones kept until now
  /// (`DownloadActivityCommandHub`).
  case takeCommands

  /// Nil for a method that does not exist and for a start or update whose
  /// state is unreadable (no title, or a phase this build does not know).
  static func parse(method: String, arguments: Any?) -> LiveActivityCall? {
    let map = arguments as? [String: Any]
    switch method {
    case "availability":
      return .availability
    case "start":
      return map.flatMap(DownloadActivityState.init(channel:)).map(LiveActivityCall.start)
    case "update":
      return map.flatMap(DownloadActivityState.init(channel:)).map(LiveActivityCall.update)
    case "takeCommands":
      return .takeCommands
    case "end":
      // An unreadable last state still ends the activity, without it.
      let last = (map?["state"] as? [String: Any]).flatMap(DownloadActivityState.init(channel:))
      return .end(last)
    default:
      return nil
    }
  }
}

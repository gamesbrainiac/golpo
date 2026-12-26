import ActivityKit
import UIKit

/// Starts, updates and ends the one download Live Activity
/// (add-search-and-downloads task 3.28). The `golpo/live_activity` channel
/// (`LiveActivityChannel.swift`, task 3.32) reads the state with
/// `DownloadActivityState(channel:)` and calls `start`, `update` and `end`;
/// Dart decides when (the "Download progress" switch, 1% steps, the return
/// to the app). No push token is ever requested, so nothing here needs an
/// entitlement.
///
/// Every failure is only logged: the activity is a convenience and a download
/// never waits for it.
@MainActor
final class DownloadActivityController {
  static let shared = DownloadActivityController()

  /// Without an update for this long the time left is no longer shown.
  static let staleAfter: TimeInterval = 120
  /// How long the last state stays on the lock screen after `end`.
  static let lingerAfterEnd = DownloadActivityPresentation.finishedLinger

  private typealias DownloadActivity = Activity<DownloadActivityAttributes>

  /// Updates run one after the other, so an old one never overtakes a new one.
  private var tail: Task<Void, Never>?
  private var ended = Set<String>()
  /// Activities whose state changes are watched (to tell a swipe from the
  /// system's own end).
  private var watched = Set<String>()
  /// The user swiped the activity away and none was started since.
  private var swipedAway = false

  var availability: LiveActivityAvailability {
    .decide(
      extensionPresent: LiveActivityAvailability.extensionPresent(in: Bundle.main.builtInPlugInsURL),
      activitiesEnabled: ActivityAuthorizationInfo().areActivitiesEnabled)
  }

  /// Shows `state`. An activity that is still there (also one from before the
  /// app was relaunched) is taken over, so there is never a second one. The
  /// system only allows a new one while the app is in the foreground. False
  /// when no activity is shown.
  @discardableResult
  func start(_ state: DownloadActivityState) -> Bool {
    switch availability {
    case .available: break
    case .disabled:
      TransferLog.i("live activity: not started: disabled")
      return false
    case .extensionMissing:
      TransferLog.i("live activity: not started: the extension is not in the app")
      return false
    }
    if update(state) == .updated { return true }
    do {
      let attributes = DownloadActivityAttributes()
      let activity: DownloadActivity
      if #available(iOS 16.2, *) {
        activity = try DownloadActivity.request(
          attributes: attributes, content: Self.content(state), pushType: nil)
      } else {
        activity = try DownloadActivity.request(
          attributes: attributes, contentState: state, pushType: nil)
      }
      swipedAway = false
      watch(activity)
      return true
    } catch {
      TransferLog.i("live activity: not started: \(TransferLog.describe(error))")
      return false
    }
  }

  /// Changes the running activity. `gone` when there is none (never started,
  /// or ended by the system at its time limit or update budget) and
  /// `dismissed` when the user swiped it away.
  @discardableResult
  func update(_ state: DownloadActivityState) -> LiveActivityUpdateResult {
    let running = self.running
    if running.isEmpty { return swipedAway ? .dismissed : .gone }
    running.forEach(watch)
    enqueue {
      for activity in running {
        if #available(iOS 16.2, *) {
          await activity.update(Self.content(state))
        } else {
          await activity.update(using: state)
        }
      }
    }
    return .updated
  }

  /// Ends the activity: at once, or after showing `last` for a few seconds.
  func end(_ last: DownloadActivityState? = nil) {
    let running = self.running
    swipedAway = false
    ended.formUnion(running.map { $0.id })
    let dismissal: ActivityUIDismissalPolicy =
      last == nil ? .immediate : .after(Date().addingTimeInterval(Self.lingerAfterEnd))
    enqueue {
      for activity in running {
        if #available(iOS 16.2, *) {
          // A finished title makes the island expand for a moment (an alert), then it stays for
          // `lingerAfterEnd`. The alert's words are the status and the filtered title.
          if let last, let alert = Self.finishedAlert(last) {
            await activity.update(Self.content(last), alertConfiguration: alert)
          }
          await activity.end(last.map { Self.content($0) }, dismissalPolicy: dismissal)
        } else {
          await activity.end(using: last, dismissalPolicy: dismissal)
        }
      }
    }
  }

  /// Notes when the user dismisses an activity the app did not end. An
  /// activity the system ended first (its time limit) reports `ended` before
  /// `dismissed`: that is not a swipe.
  private func watch(_ activity: DownloadActivity) {
    if !watched.insert(activity.id).inserted { return }
    Task { @MainActor in
      var endedBySystem = false
      for await state in activity.activityStateUpdates {
        if state == .ended { endedBySystem = true }
        if state == .dismissed {
          if !ended.contains(activity.id) && !endedBySystem { swipedAway = true }
          watched.remove(activity.id)
          return
        }
      }
      watched.remove(activity.id)
    }
  }

  private var running: [DownloadActivity] {
    DownloadActivity.activities.filter {
      !ended.contains($0.id) && $0.activityState != .ended && $0.activityState != .dismissed
    }
  }

  private func enqueue(_ work: @escaping @MainActor () async -> Void) {
    let previous = tail
    tail = Task {
      await previous?.value
      await work()
    }
  }

  @available(iOS 16.2, *)
  private static func finishedAlert(_ state: DownloadActivityState) -> AlertConfiguration? {
    let presentation = DownloadActivityPresentation(
      text: DownloadActivityText(state: state),
      osMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    guard let words = presentation.finishedAlert else { return nil }
    return AlertConfiguration(
      title: LocalizedStringResource(stringLiteral: words.title),
      body: LocalizedStringResource(stringLiteral: words.body), sound: .default)
  }

  @available(iOS 16.2, *)
  private static func content(_ state: DownloadActivityState)
    -> ActivityContent<DownloadActivityState>
  {
    ActivityContent(state: state, staleDate: Date().addingTimeInterval(staleAfter))
  }
}

#if DEBUG
  /// A made-up activity for looking at the extension without a download, in
  /// debug builds only and only when asked for by a launch argument:
  ///
  /// ```
  /// xcrun simctl launch --terminate-running-process booted me.nafiulis.golpo \
  ///   -GolpoLiveActivitySample downloading   # paused, needsAttention, finished, unknownSize, end
  /// ```
  @MainActor
  enum LiveActivitySample {
    private static var observer: NSObjectProtocol?

    static func runIfRequested() {
      guard let name = UserDefaults.standard.string(forKey: "GolpoLiveActivitySample") else {
        return
      }
      // The system starts an activity only for an app in the foreground.
      observer = NotificationCenter.default.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { _ in
        MainActor.assumeIsolated {
          observer.map(NotificationCenter.default.removeObserver)
          observer = nil
          show(name)
        }
      }
    }

    private static func show(_ name: String) {
      if name == "end" { return DownloadActivityController.shared.end() }
      DownloadActivityController.shared.start(
        DownloadActivityState(
          title: "Beacon Second Reader", phase: .init(rawValue: name) ?? .downloading,
          bytesDone: 135_000_000, totalBytes: name == "unknownSize" ? 0 : 210_000_000,
          secondsLeft: 720, queued: 2, entryId: "sample-1"))
    }
  }
#endif

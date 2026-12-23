import Flutter
import Foundation

/// The iOS transfer engine's channels (add-search-and-downloads task 3.17),
/// the same names and contract as Android's `DownloadsChannel.kt`, answered
/// by [BackgroundTransferEngine]:
///
/// Method channel `me.nafiulis.golpo/downloads`:
/// - `start(map)`: validates the request ([TransferSpec.parse]: the part
///   file must be the engine's own path for the entry and ordinal in the
///   CURRENT container, headers and validators as the plugin contract
///   allows, sizes within the limits, the allowlist in normal form), then
///   answers null; the task is made after the part file is measured, the
///   URL checked and its host pre-resolved (a refusal there is a `failed`
///   event, not an error). Error: `invalid` (fixed reason text, never the
///   value).
/// - `pause({id})`: stops the task (its resume data kept in memory for the
///   next start at the same byte); the part file stays.
/// - `cancel({id})`: stops the task, deletes the part file (the engine's own
///   path for the id, never one from Dart).
/// - `recovered()`: `[{id, state: running|finished|failed, bytes?, kind?,
///   detail?}]` for transfers of an earlier process. `failed` is the one
///   addition to the Android contract: a transfer that failed while nobody
///   listened, with its failure kind and detail, so the reason is logged
///   instead of lost (the reconciler resumes those from the part file, as
///   on Android).
/// - `acknowledge({id})`: stops the task if it runs (part file kept) and
///   forgets the transfer.
///
/// Event channel `me.nafiulis.golpo/downloads/events`: maps
/// `{id, type: progress|restarted|completed|failed, ...}`, at most one
/// progress event per 500 ms or 4 MiB per transfer.
final class DownloadsChannel: NSObject, FlutterStreamHandler {
  static let channelName = "me.nafiulis.golpo/downloads"
  static let eventsName = "me.nafiulis.golpo/downloads/events"

  private static var instance: DownloadsChannel?
  private var sink: FlutterEventSink?

  static func register(messenger: FlutterBinaryMessenger) {
    let handler = DownloadsChannel()
    instance = handler
    FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
      .setMethodCallHandler(handler.handle)
    FlutterEventChannel(name: eventsName, binaryMessenger: messenger).setStreamHandler(handler)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let engine = BackgroundTransferEngine.shared
    let raw = call.arguments as? [String: Any] ?? [:]
    // Dart's null arrives as NSNull: absent, for the parser.
    let args = raw.filter { !($0.value is NSNull) }
    func done() { DispatchQueue.main.async { result(nil) } }
    func refuse(_ message: String) {
      DispatchQueue.main.async { result(FlutterError(code: "invalid", message: message, details: nil)) }
    }
    switch call.method {
    case "start":
      if call.arguments == nil {
        refuse("arguments missing")
        return
      }
      engine.start(args) { error in
        if let error = error { refuse(error.message) } else { done() }
      }
    case "pause", "cancel", "acknowledge":
      guard let id = args["id"] as? String else {
        refuse("id missing")
        return
      }
      guard splitTransferId(id) != nil else {
        refuse("bad transfer id")
        return
      }
      switch call.method {
      case "pause": engine.pause(id, reply: done)
      case "cancel": engine.cancel(id, reply: done)
      default: engine.acknowledge(id, reply: done)
      }
    case "recovered":
      engine.recovered { list in DispatchQueue.main.async { result(list) } }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    BackgroundTransferEngine.shared.attach { [weak self] event in
      DispatchQueue.main.async { self?.sink?(event) }
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    BackgroundTransferEngine.shared.detach()
    return nil
  }
}

import Flutter
import Foundation

/// The iPhone side of "Find the place by listening" (locate-by-listening design D1). Channel
/// `golpo/listening`:
///
/// - `support(language)`: a `SpeechSupport`. Asks nothing and loads nothing.
/// - `prepare(language, languagesInUse)`: `{support, cause, system}`, after the system asked for its
///   permission or loaded the language data; the last two say what went wrong and are safe to log.
///   Dart calls it only after the listener agreed.
/// - `recognise(id, location, startMs, endMs, language, avoiding)`: `{words: [{text, startMs, endMs,
///   confidence}], system}` (times after the window's start, nil ones left out), `{failure, cause,
///   system}` with a `SpeechWindowFailure` and what is safe to log, or `{cancelled}`; each with
///   `audio: {kind, codec, rate, channels, ms}` as far as the file was read (`AudioFacts`).
///   `avoiding` is the `system` that has just failed; another one is used when it is ready.
/// - `cancel(id)`.
/// - `load()`: `{lowPower, hot}`.
/// - `facts(language)`: what each system says about a language, `[{system, ...}]` with names and
///   numbers, to explain a failure in a test. Changes nothing.
///
/// The audio comes from the book's file alone: no microphone, no server, and the shared audio
/// session is left alone.
enum ListeningChannel {
  static let name = "golpo/listening"

  @MainActor
  static func register(messenger: FlutterBinaryMessenger) {
    let engines = SpeechEngines.ofThisSystem()
    let listener = WindowListener(
      engines: engines, files: LinkedFileAccess(LinkedDocuments(store: .standard())))
    FlutterMethodChannel(name: name, binaryMessenger: messenger).setMethodCallHandler {
      call, result in
      // Method channel handlers run on the main thread.
      MainActor.assumeIsolated { handle(call, engines, listener, result) }
    }
  }

  @MainActor
  private static func handle(
    _ call: FlutterMethodCall, _ engines: SpeechEngines, _ listener: WindowListener,
    _ result: @escaping FlutterResult
  ) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    let language = arguments["language"] as? String ?? ""
    switch call.method {
    case "support":
      Task { result(await engines.choose(language).support.rawValue) }
    case "prepare":
      let inUse = Set(arguments["languagesInUse"] as? [String] ?? [])
      Task {
        let end = await engines.prepare(language, languagesInUse: inUse)
        var wire = ["support": end.support.rawValue]
        wire["cause"] = end.failed?.cause
        wire["system"] = end.system
        result(wire)
      }
    case "facts":
      Task { result(await engines.facts(language)) }
    case "recognise":
      guard let window = SpeechWindow(arguments) else {
        result(SpeechWindowOutcome.failure(.failed, cause: "bad-request").wire())
        return
      }
      listener.recognise(window) { result($0.wire($1)) }
    case "cancel":
      listener.cancel(arguments["id"] as? Int ?? 0)
      result(nil)
    case "load":
      let device = ProcessInfo.processInfo
      let hot = device.thermalState == .serious || device.thermalState == .critical
      result(["lowPower": device.isLowPowerModeEnabled, "hot": hot])
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

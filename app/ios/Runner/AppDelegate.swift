import Flutter
import Network
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Reconnects to the background download session at every launch, also
    // a background relaunch by the system, so it can deliver what happened
    // while the app was not running (add-search-and-downloads task 3.17).
    BackgroundTransferEngine.shared.activate()
    #if DEBUG
      LiveActivitySample.runIfRequested()
    #endif
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// The system relaunched (or woke) the app for events of a background
  /// session: the handler is called once the engine has received them all
  /// (`urlSessionDidFinishEvents`).
  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    if identifier == BackgroundTransferEngine.sessionIdentifier {
      BackgroundTransferEngine.shared.backgroundEvents(completionHandler)
      return
    }
    super.application(
      application, handleEventsForBackgroundURLSession: identifier,
      completionHandler: completionHandler)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoSignInStore") {
      SignInStore.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoIncomingFiles") {
      IncomingFiles.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoDocuments") {
      DocumentsChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoFreeSpace") {
      FreeSpace.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoBackupExclusion") {
      BackupExclusion.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoDownloads") {
      DownloadsChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoLiveActivity") {
      LiveActivityChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoListening") {
      ListeningChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoLocalNetworkProbe") {
      LocalNetworkProbe.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoQuietWork") {
      QuietWork.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoReadAloud") {
      ReadAloudChannel.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoRoutePicker") {
      RoutePickerViewFactory.register(registrar: registrar)
    }
  }
}

/// The sign-in web view's data store (add-plugin-runtime design D7, task
/// 4.8). Channel `me.nafiulis.golpo/sign_in_store`:
///
/// - `wipe`: removes every kind of website data (cookies, caches, local and
///   session storage, IndexedDB, service workers, ...) of the default
///   `WKWebsiteDataStore`; answers `true`. The app has no other web view, so
///   this store belongs to the sign-in sheet alone (`webview_flutter` does
///   not offer a non-persistent store, so the sheet wipes this one before
///   and after every sign-in). ASWebAuthenticationSession does not use it.
/// - `cookies` (`url`): the cookies of that store that would be sent to
///   `url`, `HttpOnly` ones included, with their attributes.
///
/// Nothing here logs a URL or a cookie value.
enum SignInStore {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/sign_in_store", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "wipe":
        wipe(result)
      case "cookies":
        let args = call.arguments as? [String: Any]
        cookies(args?["url"] as? String, result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func wipe(_ result: @escaping FlutterResult) {
    let store = WKWebsiteDataStore.default()
    store.removeData(
      ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: Date.distantPast
    ) {
      store.httpCookieStore.getAllCookies { left in
        // removeData covers cookies; anything still there is deleted one by one.
        let group = DispatchGroup()
        for cookie in left {
          group.enter()
          store.httpCookieStore.delete(cookie) { group.leave() }
        }
        group.notify(queue: .main) { result(true) }
      }
    }
  }

  private static func cookies(_ text: String?, _ result: @escaping FlutterResult) {
    guard let text = text, let url = URL(string: text), let host = url.host?.lowercased(),
      url.scheme == "https" || url.scheme == "http"
    else {
      result([])
      return
    }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { all in
      var out: [[String: Any]] = []
      for cookie in all {
        let domain = cookie.domain.lowercased()
        let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        // RFC 6265 domain match: the host itself, or a subdomain of a
        // Domain cookie's domain.
        let matches = host == bare || (domain.hasPrefix(".") && host.hasSuffix("." + bare))
        if !matches { continue }
        if cookie.isSecure && url.scheme != "https" { continue }
        out.append([
          "name": cookie.name,
          "value": cookie.value,
          "domain": cookie.domain,
          "path": cookie.path,
          "secure": cookie.isSecure,
          "httpOnly": cookie.isHTTPOnly,
        ])
      }
      DispatchQueue.main.async { result(out) }
    }
  }
}

/// Files opened with Golpo from another app (add-library task 2.13, design
/// L9). `LSSupportsOpeningDocumentsInPlace` is off in Info.plist, so the
/// system copies the file into the app's `Inbox` and Golpo imports that copy
/// once (copied, never linked), then deletes it. Channel
/// `me.nafiulis.golpo/incoming_files`, the same one Android answers:
/// `takeInitial()` returns what arrived before Dart listened as a list of
/// `{uri}` (a `file://` URL), later files are pushed with `incoming(list)`.
/// Only file URLs are passed on. Written without a device or Xcode to hand:
/// not yet run on iOS.
enum IncomingFiles {
  private static var channel: FlutterMethodChannel?
  private static var pending: [[String: Any]] = []
  private static var listening = false

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/incoming_files", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { call, result in
      if call.method == "takeInitial" {
        listening = true
        let files = pending
        pending = []
        result(files)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  static func accept(_ urls: [URL]) {
    let files: [[String: Any]] = urls.filter { $0.isFileURL }.map { ["uri": $0.absoluteString] }
    if files.isEmpty { return }
    if listening, let channel = channel {
      channel.invokeMethod("incoming", arguments: files)
    } else {
      pending.append(contentsOf: files)
    }
  }
}

/// Free space for downloads and companion texts (add-search-and-downloads
/// task 3.39). Channel `me.nafiulis.golpo/free_space`, the same one Android
/// answers: `freeBytes(path)` returns the bytes the app can still write
/// under `path` (the volume's available capacity for important usage, else
/// its plain available capacity) as an integer. `path` must lie inside the
/// app's home folder or its caches (error `outside` otherwise); a failure is
/// the error `other`. Written without a device or Xcode to hand: not yet run
/// on iOS.
enum FreeSpace {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/free_space", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "freeBytes" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      guard let path = args?["path"] as? String else {
        result(FlutterError(code: "other", message: "path missing", details: nil))
        return
      }
      DispatchQueue.global(qos: .utility).async {
        let answer = freeBytes(path)
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  private static func freeBytes(_ path: String) -> Any {
    let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    var url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
    if !(url.path == home || url.path.hasPrefix(home + "/")) {
      return FlutterError(code: "outside", message: "Not inside the app's storage", details: nil)
    }
    // The folder may not exist yet: measure its nearest parent.
    while !FileManager.default.fileExists(atPath: url.path) && url.path != home {
      url = url.deletingLastPathComponent()
    }
    do {
      let values = try url.resourceValues(forKeys: [
        .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
      ])
      if let important = values.volumeAvailableCapacityForImportantUsage {
        return NSNumber(value: important)
      }
      if let plain = values.volumeAvailableCapacity {
        return NSNumber(value: plain)
      }
      return FlutterError(code: "other", message: "no capacity", details: nil)
    } catch {
      return FlutterError(code: "other", message: error.localizedDescription, details: nil)
    }
  }
}

/// Keeps the audio, cover, text and download directories out of iCloud and
/// device backups (add-library design decision 16, task 1.19). Channel
/// `me.nafiulis.golpo/backup_exclusion`:
///
/// - `exclude` (`paths`: absolute directory paths): for each path inside the
///   app's own container, creates the directory when it is missing and sets
///   `isExcludedFromBackup` on it; answers the number of directories flagged.
///   A path outside the container is the error `outside`; a failure is the
///   error `other`. Idempotent: the app calls it at every start, because the
///   flag is lost when a directory is deleted and recreated.
///
/// iOS has no Info.plist key for this: the flag is a per-URL resource value.
/// Written without a device or Xcode to hand: not yet run on iOS.
enum BackupExclusion {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/backup_exclusion", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "exclude" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      guard let paths = args?["paths"] as? [String] else {
        result(FlutterError(code: "other", message: "paths missing", details: nil))
        return
      }
      result(exclude(paths))
    }
  }

  static func exclude(_ paths: [String]) -> Any {
    let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
    var done = 0
    for path in paths {
      var url = URL(fileURLWithPath: path)
      let resolved = url.resolvingSymlinksInPath().path
      if !(resolved == home || resolved.hasPrefix(home + "/")) {
        return FlutterError(code: "outside", message: "Not inside the app's storage", details: nil)
      }
      do {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        done += 1
      } catch {
        return FlutterError(code: "other", message: error.localizedDescription, details: nil)
      }
    }
    return NSNumber(value: done)
  }
}

/// Whether work that nobody waits for may run now (add-book-summaries task
/// 4.2). Channel `me.nafiulis.golpo/quiet_work`, the same one Android answers:
/// `conditions` returns `charging` (also when the battery is full) and
/// `unmetered` (connected, and neither a mobile network, a personal hotspot
/// nor Low Data Mode). It connects to nothing. Written without a device to
/// hand: not yet run on iOS; the simulator reports no battery.
enum QuietWork {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/quiet_work", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "conditions" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let device = UIDevice.current
      device.isBatteryMonitoringEnabled = true
      let charging = device.batteryState == .charging || device.batteryState == .full
      // The first path comes at once; the monitor is needed for that one only.
      let monitor = NWPathMonitor()
      monitor.pathUpdateHandler = { path in
        monitor.pathUpdateHandler = nil
        monitor.cancel()
        let unmetered = path.status == .satisfied && !path.isExpensive && !path.isConstrained
        result(["charging": charging, "unmetered": unmetered])
      }
      monitor.start(queue: .main)
    }
  }
}

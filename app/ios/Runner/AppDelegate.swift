import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoSignInStore") {
      SignInStore.register(messenger: registrar.messenger())
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "GolpoIncomingFiles") {
      IncomingFiles.register(messenger: registrar.messenger())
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

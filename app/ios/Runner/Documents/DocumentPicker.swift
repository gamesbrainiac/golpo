import Flutter
import UIKit
import UniformTypeIdentifiers

/// The system's document picker in open mode (add-library design L11, task 2.30): it hands over the
/// chosen files themselves, never copies (`asCopy: false`), and Golpo keeps a bookmark to each.
/// Channel `me.nafiulis.golpo/document_picker`:
///
/// - `pickFiles()`: `[{uri, displayName, size}]`; a file Golpo could not keep access to is
///   `{displayName, error}`. Null when the user cancelled.
/// - `pickFolder()`: the same for one folder.
/// - the call `picked` goes to Dart when the picker closes with a choice, before the bookmarks are
///   made, so the app can show progress at once.
///
/// Debug builds only: `linkForTest(path, folder)` answers as if the user had chosen `path`. No test
/// can tap the system's picker, so the simulator journeys "ios-link" and "ios-linked-playback" enter
/// here, directly below it. `heldForTest()` says how many files and player lists hold access now.
final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
  static let name = "me.nafiulis.golpo/document_picker"

  private let channel: FlutterMethodChannel
  private let documents: LinkedDocuments
  private let queue: DispatchQueue
  private var pending: FlutterResult?
  private var picksFolder = false
  private weak var shown: UIDocumentPickerViewController?

  static func register(
    messenger: FlutterBinaryMessenger, documents: LinkedDocuments, queue: DispatchQueue
  ) {
    let picker = DocumentPicker(
      channel: FlutterMethodChannel(name: name, binaryMessenger: messenger),
      documents: documents, queue: queue)
    picker.channel.setMethodCallHandler { call, result in picker.handle(call, result) }
  }

  private init(channel: FlutterMethodChannel, documents: LinkedDocuments, queue: DispatchQueue) {
    self.channel = channel
    self.documents = documents
    self.queue = queue
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "pickFiles": present(folder: false, result)
    case "pickFolder": present(folder: true, result)
    #if DEBUG
      case "linkForTest":
        let args = call.arguments as? [String: Any]
        guard let path = args?["path"] as? String else {
          result(DocumentsChannel.error(LinkedDocumentFailure.other))
          return
        }
        link([URL(fileURLWithPath: path)], folder: args?["folder"] as? Bool ?? false, result)
      case "heldForTest":
        queue.async { [documents] in
          let held = documents.heldCount
          DispatchQueue.main.async { result(held) }
        }
    #endif
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func present(folder: Bool, _ result: @escaping FlutterResult) {
    if pending != nil && shown?.presentingViewController != nil {
      result(DocumentsChannel.error(LinkedDocumentFailure.other))
      return
    }
    // A picker that went away without a word was cancelled.
    finish(nil)
    guard let presenter = Self.topController() else {
      result(DocumentsChannel.error(LinkedDocumentFailure.other))
      return
    }
    // Every file, not only audio: a type filter would grey out .m4b and .opus files the system does
    // not know. The import checks what was chosen.
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: folder ? [.folder] : [.item], asCopy: false)
    picker.allowsMultipleSelection = !folder
    picker.delegate = self
    pending = result
    picksFolder = folder
    shown = picker
    presenter.present(picker, animated: true)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]
  ) {
    guard let result = pending else { return }
    if urls.isEmpty {
      finish(nil)
      return
    }
    pending = nil
    channel.invokeMethod("picked", arguments: nil)
    link(urls, folder: picksFolder, result)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }

  private func finish(_ answer: Any?) {
    let result = pending
    pending = nil
    result?(answer)
  }

  private func link(_ urls: [URL], folder: Bool, _ result: @escaping FlutterResult) {
    queue.async { [documents] in
      let answer = urls.map { url -> [String: Any] in
        do {
          let pick = try documents.link(url, isFolder: folder)
          var map: [String: Any] = ["uri": pick.address, "displayName": pick.name]
          map["size"] = pick.size
          return map
        } catch {
          let failure = error as? LinkedDocumentFailure ?? .other
          return ["displayName": url.lastPathComponent, "error": failure.rawValue]
        }
      }
      DispatchQueue.main.async { result(answer) }
    }
  }

  private static func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}

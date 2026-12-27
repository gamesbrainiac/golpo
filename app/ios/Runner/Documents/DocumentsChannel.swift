import Flutter
import Foundation

/// The iOS side of channel `me.nafiulis.golpo/documents` (add-library design L11, task 2.30): the
/// calls and answers of `DocumentsChannel.kt`, over `LinkedDocuments`.
///
/// - `persistedGrants()`: `[{uri, persistedAtMs}]`.
/// - `platformGrantLimit()`: iOS sets none for kept bookmarks, so a number nobody reaches.
/// - `takeGrant(uri)`: checks that access is still there; only the picker can give it.
/// - `releaseGrant(uri)`.
/// - `stat(uris)`: per uri `{uri, displayName, size, lastModified, downloaded}` or `{uri, error, message}`.
/// - `listTree(treeUri, maxDepth, maxEntries, ignoreDeeper)`.
/// - `open(uri)`: `{handle, fd, size}`; the file's access is kept until `close(handle)`.
/// - `hold(uris)` (iOS only, for the player): `{handle, files}`, per uri `{path}` or `{error}`; access
///   to all of them is kept until `close(handle)`.
///
/// Error codes: `revoked`, `notFound`, `notDownloaded`, `limitExceeded`, `other`. `notSeekable` and
/// `openStream` do not exist here: a file is either on the device, and readable in place, or not
/// downloaded. Everything runs on one background queue and answers on the main thread.
enum DocumentsChannel {
  static let name = "me.nafiulis.golpo/documents"

  static func register(messenger: FlutterBinaryMessenger) {
    let documents = LinkedDocuments(store: .standard())
    let queue = DispatchQueue(label: "me.nafiulis.golpo.documents", qos: .userInitiated)
    FlutterMethodChannel(name: name, binaryMessenger: messenger).setMethodCallHandler {
      call, result in
      queue.async {
        let answer = reply(call, documents)
        DispatchQueue.main.async { result(answer) }
      }
    }
    DocumentPicker.register(messenger: messenger, documents: documents, queue: queue)
  }

  static func error(_ error: Error) -> FlutterError {
    let failure = error as? LinkedDocumentFailure ?? .other
    return FlutterError(code: failure.rawValue, message: failure.message, details: nil)
  }

  private static func reply(_ call: FlutterMethodCall, _ documents: LinkedDocuments) -> Any? {
    let args = call.arguments as? [String: Any] ?? [:]
    let uri = args["uri"] as? String ?? ""
    do {
      switch call.method {
      case "persistedGrants":
        return documents.grants().map { ["uri": $0.address, "persistedAtMs": $0.savedAtMs] as [String: Any] }
      case "platformGrantLimit":
        return 1_000_000
      case "takeGrant":
        try documents.verify(uri)
        return nil
      case "releaseGrant":
        try documents.release(uri)
        return nil
      case "stat":
        return (args["uris"] as? [String] ?? []).map { stat($0, documents) }
      case "listTree":
        return try documents.list(
          args["treeUri"] as? String ?? "", maxDepth: args["maxDepth"] as? Int ?? 8,
          maxEntries: args["maxEntries"] as? Int ?? 20000,
          ignoreDeeper: args["ignoreDeeper"] as? Bool ?? false
        ).map { entry in
          var map = fields(entry)
          map["relativePath"] = entry.path
          map["isDirectory"] = entry.isFolder
          return map
        }
      case "open":
        let file = try documents.open(uri)
        return ["handle": file.handle, "fd": Int(file.descriptor), "size": file.size] as [String: Any]
      case "hold":
        let held = documents.hold(args["uris"] as? [String] ?? [])
        let files = held.files.map { file -> [String: Any] in
          switch file {
          case .success(let path): return ["path": path]
          case .failure(let failure): return ["error": failure.rawValue]
          }
        }
        return ["handle": held.handle, "files": files] as [String: Any]
      case "close":
        documents.close(args["handle"] as? Int ?? 0)
        return nil
      default:
        return FlutterMethodNotImplemented
      }
    } catch {
      return Self.error(error)
    }
  }

  private static func stat(_ uri: String, _ documents: LinkedDocuments) -> [String: Any] {
    do {
      var map = fields(try documents.info(uri))
      map["uri"] = uri
      return map
    } catch {
      let failure = error as? LinkedDocumentFailure ?? .other
      return ["uri": uri, "error": failure.rawValue, "message": failure.message]
    }
  }

  private static func fields(_ info: LinkedDocuments.Info) -> [String: Any] {
    var map: [String: Any] = ["uri": info.address, "displayName": info.name]
    map["size"] = info.size
    map["lastModified"] = info.modifiedMs
    map["downloaded"] = info.isDownloaded
    return map
  }
}

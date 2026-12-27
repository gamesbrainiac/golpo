import Foundation

/// Why a call on a linked file failed. The raw values are the error codes of the `documents`
/// channel. The message is one of these fixed sentences: never a path, a file name, a bookmark or
/// the text of a system error, which can hold them.
enum LinkedDocumentFailure: String, Error {
  case revoked, notFound, notDownloaded, limitExceeded, other

  var message: String {
    switch self {
    case .revoked: return "Access to the file was removed."
    case .notFound: return "The file is gone."
    case .notDownloaded: return "The file is not downloaded to this device."
    case .limitExceeded: return "The folder has too many files or levels."
    case .other: return "The file cannot be read."
    }
  }

  /// From a failed POSIX call.
  init(errno code: Int32) {
    switch code {
    case ENOENT, ENOTDIR: self = .notFound
    case EACCES, EPERM: self = .revoked
    // The system refused to fetch a file that lives in the cloud only.
    case EDEADLK: self = .notDownloaded
    default: self = .other
    }
  }

  /// From a bookmark that did not resolve.
  init(resolving error: Error) {
    switch (error as? CocoaError)?.code {
    case .fileNoSuchFile?, .fileReadNoSuchFile?: self = .notFound
    case .fileReadNoPermission?, .fileReadCorruptFile?: self = .revoked
    default: self = .other
    }
  }
}

/// The system calls behind bookmarks; the checks in `RunnerTests/LinkedDocuments` replace it.
protocol BookmarkSystem {
  func bookmark(for url: URL) throws -> Data
  func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool)
  func beginAccess(_ url: URL) -> Bool
  func endAccess(_ url: URL)
  /// False for a file whose content is only in iCloud Drive or another cloud service.
  func isDownloaded(_ url: URL) -> Bool
}

struct FoundationBookmarkSystem: BookmarkSystem {
  func bookmark(for url: URL) throws -> Data {
    try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  /// `withoutImplicitStartAccessing`: resolving would otherwise open access that nothing closes.
  func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
    var stale = false
    let url = try URL(
      resolvingBookmarkData: bookmark,
      options: [.withoutUI, .withoutMounting, .withoutImplicitStartAccessing],
      relativeTo: nil, bookmarkDataIsStale: &stale)
    return (url, stale)
  }

  func beginAccess(_ url: URL) -> Bool { url.startAccessingSecurityScopedResource() }
  func endAccess(_ url: URL) { url.stopAccessingSecurityScopedResource() }

  func isDownloaded(_ url: URL) -> Bool {
    let values = try? url.resourceValues(forKeys: [
      .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
    ])
    if values?.isUbiquitousItem == true, values?.ubiquitousItemDownloadingStatus == .notDownloaded {
      return false
    }
    // SF_DATALESS: an entry without its content, whichever cloud service it belongs to.
    var info = stat()
    return lstat(url.path, &info) != 0 || info.st_flags & 0x4000_0000 == 0
  }
}

/// Access to one picked item while it is used: begun here, ended exactly once, also when the owner
/// forgets. The system may answer that no access was needed; then nothing is ended either.
final class ScopedAccess {
  private let url: URL
  private let system: BookmarkSystem
  private var active: Bool

  init(_ url: URL, _ system: BookmarkSystem) {
    self.url = url
    self.system = system
    active = system.beginAccess(url)
  }

  func end() {
    guard active else { return }
    active = false
    system.endAccess(url)
  }

  deinit { end() }
}

/// Read-only access to the files and folders the user picked to be linked in place: what
/// `DocumentsChannel.kt` does on Android, over bookmarks (design L11). A bookmark follows a file
/// that is renamed or moved; one that went stale is written anew. Nothing here writes to, moves or
/// deletes a file of the user.
///
/// Not thread-safe: `DocumentsChannel` and `DocumentPicker` call it on one serial queue.
final class LinkedDocuments {
  /// An item the user just picked.
  struct Pick: Equatable {
    let address: String
    let name: String
    let size: Int64?
  }

  struct Info: Equatable {
    let address: String
    let name: String
    /// Path below the picked folder (`Disc 1/01.mp3`); empty for the picked item itself.
    let path: String
    let isFolder: Bool
    /// Nil for a folder, and when only the cloud knows it.
    let size: Int64?
    let modifiedMs: Int64?
    /// False when only the cloud has its content: it is there, and `open` refuses it.
    let isDownloaded: Bool
  }

  /// One file of a player's list: where it is now, or why it cannot be played.
  typealias Playable = Result<String, LinkedDocumentFailure>

  /// What `close` gives back: an open descriptor, or the files a player holds.
  private struct Opened {
    var descriptor: Int32?
    let access: [ScopedAccess]
  }

  private let store: BookmarkStore
  private let system: BookmarkSystem
  private var opened: [Int: Opened] = [:]
  private var nextHandle = 1

  init(store: BookmarkStore, system: BookmarkSystem = FoundationBookmarkSystem()) {
    self.store = store
    self.system = system
  }

  // MARK: Grants

  /// Keeps access to a picked [url] for good.
  func link(_ url: URL, isFolder: Bool) throws -> Pick {
    let access = ScopedAccess(url, system)
    defer { access.end() }
    let address = BookmarkAddress.new()
    do {
      try store.write(
        .init(
          bookmark: system.bookmark(for: url), isFolder: isFolder,
          savedAtMs: Int64(Date().timeIntervalSince1970 * 1000)),
        id: address.id)
    } catch {
      throw LinkedDocumentFailure.revoked
    }
    let size = isFolder ? nil : (try? attributes(of: url)).map { Int64($0.st_size) }
    return Pick(address: address.text, name: url.lastPathComponent, size: size)
  }

  /// The kept items, address to the time they were saved.
  func grants() -> [(address: String, savedAtMs: Int64)] {
    store.all().map { (BookmarkAddress(id: $0.key).text, $0.value.savedAtMs) }
      .sorted { $0.address < $1.address }
  }

  /// Fails unless the item is still kept and reachable. (iOS gives access only through the picker,
  /// so nothing can be taken here, as opposed to Android.)
  func verify(_ text: String) throws {
    try reach(text) { _, _ in }
  }

  func release(_ text: String) throws {
    guard let address = BookmarkAddress(text), address.isGrant else { return }
    do { try store.delete(address.id) } catch { throw LinkedDocumentFailure.other }
  }

  // MARK: Reading

  /// A file that is not downloaded is there, so it has an answer; `open` refuses it.
  func info(_ text: String) throws -> Info {
    try reach(text) { url, address in try self.info(url, address) }
  }

  /// Everything below a picked folder, a folder before what it holds. Hidden files and links are
  /// left out.
  func list(_ text: String, maxDepth: Int, maxEntries: Int, ignoreDeeper: Bool) throws -> [Info] {
    try reach(text) { root, address in
      var out: [Info] = []
      func walk(_ folder: URL, _ address: BookmarkAddress, _ depth: Int) throws {
        let names: [String]
        do {
          names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        } catch {
          throw LinkedDocumentFailure(resolving: error)
        }
        for name in Set(names.compactMap(Self.visibleName)).sorted() {
          let url = folder.appendingPathComponent(name)
          if Self.isSymbolicLink(url) { continue }
          if out.count >= maxEntries { throw LinkedDocumentFailure.limitExceeded }
          // Gone since the folder was read: not in the list.
          guard let entry = try? self.info(url, address.child(name)) else { continue }
          out.append(entry)
          if !entry.isFolder { continue }
          if depth + 1 > maxDepth {
            if ignoreDeeper { continue }
            throw LinkedDocumentFailure.limitExceeded
          }
          try walk(url, address.child(name), depth + 1)
        }
      }
      try walk(root, address, address.path.count)
      return out
    }
  }

  /// Opens a file for reading. Access to it lasts until `close`.
  func open(_ text: String) throws -> (handle: Int, descriptor: Int32, size: Int64) {
    let (url, _, access) = try begin(text)
    do {
      try checkReadable(url)
      let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC)
      guard descriptor >= 0 else { throw LinkedDocumentFailure(errno: errno) }
      var now = stat()
      guard fstat(descriptor, &now) == 0, now.st_mode & S_IFMT == S_IFREG else {
        Darwin.close(descriptor)
        throw LinkedDocumentFailure.other
      }
      return (keep(Opened(descriptor: descriptor, access: [access])), descriptor, Int64(now.st_size))
    } catch {
      access.end()
      throw error
    }
  }

  /// Finds the files of a player's list and keeps access to them until `close(handle)`, however long
  /// that is: the player opens a file by its path, and a later one of the list only when it gets
  /// there. Access is begun once per picked item, so once for a whole folder.
  ///
  /// A file that is only in the cloud is refused like in `open`: playing it would make the system
  /// download it unasked.
  func hold(_ texts: [String]) -> (handle: Int, files: [Playable]) {
    var roots: [String: Result<(URL, ScopedAccess), LinkedDocumentFailure>] = [:]
    let files = texts.map { text -> Playable in
      guard let address = BookmarkAddress(text) else { return .failure(.revoked) }
      let root = roots[address.id] ?? asResult { try beginRoot(address.id) }
      roots[address.id] = root
      return root.flatMap { found in
        asResult {
          let url = try locate(address, in: found.0)
          try checkReadable(url)
          return url.path
        }
      }
    }
    let access = roots.values.compactMap { try? $0.get().1 }
    return (keep(Opened(descriptor: nil, access: access)), files)
  }

  /// Closing twice is harmless.
  func close(_ handle: Int) {
    guard let file = opened.removeValue(forKey: handle) else { return }
    if let descriptor = file.descriptor { Darwin.close(descriptor) }
    file.access.forEach { $0.end() }
  }

  /// Open files and player lists that were not closed yet.
  var heldCount: Int { opened.count }

  private func keep(_ file: Opened) -> Int {
    let handle = nextHandle
    nextHandle += 1
    opened[handle] = file
    return handle
  }

  private func asResult<T>(_ body: () throws -> T) -> Result<T, LinkedDocumentFailure> {
    Result(catching: body).mapError { $0 as? LinkedDocumentFailure ?? .other }
  }

  private func checkReadable(_ url: URL) throws {
    guard let found = try existing(url), system.isDownloaded(url) else {
      throw LinkedDocumentFailure.notDownloaded
    }
    guard found.st_mode & S_IFMT == S_IFREG else { throw LinkedDocumentFailure.other }
  }

  // MARK: Finding the file

  private func reach<T>(_ text: String, _ body: (URL, BookmarkAddress) throws -> T) throws -> T {
    let (url, address, access) = try begin(text)
    defer { access.end() }
    if address.isGrant { _ = try existing(url) }
    return try body(url, address)
  }

  /// Finds the file and begins access to the picked item that covers it. The caller ends it; on a
  /// failure it is ended here.
  private func begin(_ text: String) throws -> (URL, BookmarkAddress, ScopedAccess) {
    guard let address = BookmarkAddress(text) else { throw LinkedDocumentFailure.revoked }
    let (root, access) = try beginRoot(address.id)
    do {
      return (try locate(address, in: root), address, access)
    } catch {
      access.end()
      throw error
    }
  }

  private func beginRoot(_ id: String) throws -> (URL, ScopedAccess) {
    guard let entry = store.read(id) else { throw LinkedDocumentFailure.revoked }
    let found: (url: URL, isStale: Bool)
    do {
      found = try system.resolve(entry.bookmark)
    } catch {
      throw LinkedDocumentFailure(resolving: error)
    }
    // A bookmark follows its file into the Files app's "Recently Deleted" too.
    if found.url.pathComponents.contains(".Trash") { throw LinkedDocumentFailure.notFound }
    let access = ScopedAccess(found.url, system)
    if found.isStale, let fresh = try? system.bookmark(for: found.url) {
      // Best effort: the old bookmark still works, and the next use tries again.
      var renewed = entry
      renewed.bookmark = fresh
      try? store.write(renewed, id: id)
    }
    return (found.url, access)
  }

  /// The file [address] names below its picked item, which is at [root].
  private func locate(_ address: BookmarkAddress, in root: URL) throws -> URL {
    let url = address.path.reduce(root) { $0.appendingPathComponent($1) }
    if !address.isGrant && !Self.isInside(url, root) { throw LinkedDocumentFailure.notFound }
    return url
  }

  private func info(_ url: URL, _ address: BookmarkAddress) throws -> Info {
    let found = try existing(url)
    let isFolder = found.map { $0.st_mode & S_IFMT == S_IFDIR } ?? false
    return Info(
      address: address.text, name: url.lastPathComponent,
      path: address.path.joined(separator: "/"),
      isFolder: isFolder,
      size: isFolder ? nil : found.map { Int64($0.st_size) },
      modifiedMs: found.map {
        Int64($0.st_mtimespec.tv_sec) * 1000 + Int64($0.st_mtimespec.tv_nsec) / 1_000_000
      },
      isDownloaded: isFolder || (found != nil && system.isDownloaded(url)))
  }

  /// The attributes of [url], or nil for one that only its cloud placeholder stands for.
  private func existing(_ url: URL) throws -> stat? {
    do {
      return try attributes(of: url)
    } catch LinkedDocumentFailure.notFound where Self.hasPlaceholder(url) {
      return nil
    }
  }

  private func attributes(of url: URL) throws -> stat {
    var info = stat()
    guard stat(url.path, &info) == 0 else { throw LinkedDocumentFailure(errno: errno) }
    return info
  }

  // MARK: Names

  /// iCloud Drive can keep `.Name.mp3.icloud` in place of a `Name.mp3` that is not downloaded.
  private static func hasPlaceholder(_ url: URL) -> Bool {
    let name = ".\(url.lastPathComponent).icloud"
    return FileManager.default.fileExists(
      atPath: url.deletingLastPathComponent().appendingPathComponent(name).path)
  }

  /// The name to list for a directory entry; nil for a hidden one.
  private static func visibleName(_ name: String) -> String? {
    guard name.hasPrefix(".") else { return name }
    guard name.hasSuffix(".icloud"), name.count > 8 else { return nil }
    return String(name.dropFirst().dropLast(7))
  }

  private static func isSymbolicLink(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
  }

  private static func isInside(_ url: URL, _ folder: URL) -> Bool {
    // The parent is resolved, not the file: one that is only in iCloud has no path to resolve.
    let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
    let root = folder.resolvingSymlinksInPath().path
    return (parent == root || parent.hasPrefix(root + "/")) && !isSymbolicLink(url)
  }
}

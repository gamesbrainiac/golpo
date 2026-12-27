import Foundation

/// The security-scoped bookmarks Golpo keeps (task 2.30): one small file per picked file or folder
/// in `Library/Application Support/LinkedBookmarks`. It plays the part Android's own list of
/// persisted grants plays there: the library refers to an entry by its id, and an entry no book
/// refers to is released by the same start-up sweep.
///
/// It is not a table of the library database on purpose: bookmark data belongs to this device only,
/// so it stays out of the library file, out of Golpo's backup and out of Dart altogether, and the
/// folder is flagged to be left out of device backups. Nothing here logs.
struct BookmarkStore {
  struct Entry: Codable, Equatable {
    var bookmark: Data
    var isFolder: Bool
    var savedAtMs: Int64
  }

  let folder: URL

  static func standard() -> BookmarkStore {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return BookmarkStore(folder: support.appendingPathComponent("LinkedBookmarks", isDirectory: true))
  }

  /// Every readable entry by id. A damaged one is left out: its book then says that access was
  /// removed, and "Find the file" brings it back.
  func all() -> [String: Entry] {
    let files =
      (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
      ?? []
    var out: [String: Entry] = [:]
    for file in files where file.pathExtension == "plist" {
      let id = file.deletingPathExtension().lastPathComponent
      if BookmarkAddress(BookmarkAddress.scheme + id) != nil, let entry = read(id) {
        out[id] = entry
      }
    }
    return out
  }

  func read(_ id: String) -> Entry? {
    guard let data = try? Data(contentsOf: file(id)) else { return nil }
    return try? PropertyListDecoder().decode(Entry.self, from: data)
  }

  func write(_ entry: Entry, id: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var flagged = folder
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try flagged.setResourceValues(values)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .binary
    try encoder.encode(entry).write(to: file(id), options: .atomic)
  }

  /// Deleting an absent entry is not an error.
  func delete(_ id: String) throws {
    do {
      try FileManager.default.removeItem(at: file(id))
    } catch let error as CocoaError where error.code == .fileNoSuchFile {
      return
    }
  }

  private func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).plist") }
}

import Foundation

/// What Golpo's library stores for a linked file on iOS (add-library design L11, task 2.30), where
/// Android stores a `content:` address:
///
/// - `bookmark:<id>`: a picked file, or a picked folder (the "grant"),
/// - `bookmark:<id>/<path>`: a file inside a picked folder, each path part percent-encoded.
///
/// `<id>` is a random UUID that names an entry of `BookmarkStore`. It says nothing about the file
/// and is worthless on another device; the bookmark data itself never leaves the store.
struct BookmarkAddress: Equatable {
  static let scheme = "bookmark:"

  let id: String
  /// The path below the picked folder; empty for the picked item itself.
  let path: [String]

  var isGrant: Bool { path.isEmpty }

  init(id: String, path: [String] = []) {
    self.id = id
    self.path = path
  }

  /// Nil for anything but an address this app wrote: `..`, an empty part or a part that holds a
  /// slash could otherwise lead out of the picked folder.
  init?(_ text: String) {
    guard text.hasPrefix(Self.scheme) else { return nil }
    var parts = text.dropFirst(Self.scheme.count)
      .split(separator: "/", omittingEmptySubsequences: false).map(String.init)
    let id = parts.removeFirst()
    guard UUID(uuidString: id) != nil, id == id.lowercased() else { return nil }
    var path: [String] = []
    for part in parts {
      guard let name = part.removingPercentEncoding, Self.isName(name) else { return nil }
      path.append(name)
    }
    self.init(id: id, path: path)
  }

  static func new() -> BookmarkAddress {
    BookmarkAddress(id: UUID().uuidString.lowercased())
  }

  func child(_ name: String) -> BookmarkAddress {
    BookmarkAddress(id: id, path: path + [name])
  }

  var text: String {
    ([Self.scheme + id]
      + path.map { $0.addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "" })
      .joined(separator: "/")
  }

  private static let plain = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

  private static func isName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
  }
}

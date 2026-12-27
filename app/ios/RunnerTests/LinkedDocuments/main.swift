import Foundation

// Linked files on iOS (add-library task 2.30) without a simulator: `run.sh` next to this file. The
// first part uses the Mac's real bookmarks on files in a temporary folder; the second a stand-in for
// the system, for what a Mac cannot produce (iCloud, lost access) and to count every begin and end
// of access. Exit status 0 when every check passes.

var failures: [String] = []
var checks = 0

func expect<T: Equatable>(_ got: T, _ want: T, _ what: String) {
  checks += 1
  if got != want { failures.append("\(what): wanted \(want), got \(got)") }
}

/// The failure `body` ends with, or nil.
func failure<T>(_ body: () throws -> T) -> LinkedDocumentFailure? {
  do {
    _ = try body()
    return nil
  } catch { return error as? LinkedDocumentFailure }
}

let work = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let files = FileManager.default

func write(_ path: String, _ text: String = "audio") -> URL {
  let url = work.appendingPathComponent(path)
  try! files.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  try! Data(text.utf8).write(to: url)
  return url
}

func move(_ from: URL, _ to: String) {
  let target = work.appendingPathComponent(to)
  try! files.createDirectory(
    at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
  try! files.moveItem(at: from, to: target)
}

func content(_ documents: LinkedDocuments, _ address: String) throws -> String {
  let file = try documents.open(address)
  defer { documents.close(file.handle) }
  var bytes = [UInt8](repeating: 0, count: Int(file.size))
  let count = pread(file.descriptor, &bytes, bytes.count, 0)
  return String(decoding: bytes.prefix(max(count, 0)), as: UTF8.self)
}

// MARK: Addresses

let id = "0f8fad5b-d9cb-469f-a165-70867728950e"
expect(BookmarkAddress("bookmark:\(id)"), BookmarkAddress(id: id), "a picked file")
let child = BookmarkAddress(id: id).child("Disc 1").child("Část #1 100%.mp3")
expect(BookmarkAddress(child.text), child, "a file in a folder survives the round trip")
expect(child.text.contains(" ") || child.text.contains("#"), false, "the address is a plain URI")
for bad in [
  "", "bookmark:", "content://a", "bookmark:../x", "bookmark:\(id)/..", "bookmark:\(id)/a/../b",
  "bookmark:\(id)/", "bookmark:\(id)//a", "bookmark:\(id)/a%2Fb", "bookmark:\(id)/%2E%2E",
  "bookmark:\(id)/%00", "bookmark:\(id.uppercased())", "/bookmark:\(id)",
] {
  expect(BookmarkAddress(bad) == nil, true, "refused address \(bad)")
}

// MARK: The Mac's own bookmarks

let store = BookmarkStore(folder: work.appendingPathComponent("store"))
let real = LinkedDocuments(store: store)
let book = write("Files/Dune.m4b", "spice")
let pick = try real.link(book, isFolder: false)
expect(pick.name, "Dune.m4b", "name of a pick")
expect(pick.size, 5, "size of a pick")
expect(real.grants().map { $0.address }, [pick.address], "the pick is kept")
expect(try content(real, pick.address), "spice", "read in place")
expect(
  try files.contentsOfDirectory(atPath: store.folder.path).count, 1,
  "one bookmark is stored, and no audio")
let flag = try store.folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
expect(flag.isExcludedFromBackup, true, "the bookmarks stay out of a device backup")

let again = LinkedDocuments(store: store)
expect(try content(again, pick.address), "spice", "read after a restart")
move(book, "Files/Dune (new).m4b")
expect(try again.info(pick.address).name, "Dune (new).m4b", "a renamed file is found")
move(work.appendingPathComponent("Files/Dune (new).m4b"), "Elsewhere/Dune.m4b")
expect(try content(again, pick.address), "spice", "a moved file is found")
move(work.appendingPathComponent("Elsewhere/Dune.m4b"), ".Trash/Dune.m4b")
expect(failure { try again.info(pick.address) }, .notFound, "a file in Recently Deleted is gone")
try files.removeItem(at: work.appendingPathComponent(".Trash/Dune.m4b"))
expect(failure { try again.info(pick.address) }, .notFound, "a deleted file is gone")
expect(failure { try again.open(pick.address) }, .notFound, "and cannot be opened")
expect(again.grants().count, 1, "its bookmark stays until it is released")
try again.release(pick.address)
try again.release(pick.address)
expect(again.grants().count, 0, "released, twice is harmless")
expect(failure { try again.info(pick.address) }, .revoked, "no access after the release")

// A folder.
_ = write("Album/Disc 1/02.mp3", "two")
_ = write("Album/Disc 1/01.mp3", "one")
_ = write("Album/cover.jpg")
_ = write("Album/.hidden.mp3")
_ = write("Album/.03.mp3.icloud")
let secret = write("Private/secret.mp3")
let album = work.appendingPathComponent("Album")
try files.createSymbolicLink(
  at: album.appendingPathComponent("link.mp3"), withDestinationURL: secret)
let folder = try real.link(album, isFolder: true)
expect(folder.name, "Album", "name of a folder")
let listed = try real.list(folder.address, maxDepth: 8, maxEntries: 100, ignoreDeeper: false)
expect(
  listed.map { $0.path }, ["03.mp3", "Disc 1", "Disc 1/01.mp3", "Disc 1/02.mp3", "cover.jpg"],
  "the folder's files, without hidden ones and links")
expect(listed.map { $0.isFolder }, [false, true, false, false, false], "folders are marked")
expect(try content(real, listed[2].address), "one", "a file of the folder is read in place")
expect(real.grants().count, 1, "one bookmark covers the folder")
expect(listed[0].size, nil, "a file that is only in iCloud has no size")
expect(failure { try real.open(listed[0].address) }, .notDownloaded, "and is not opened")
expect(
  failure { try real.open(folder.address + "/link.mp3") }, .notFound, "a link out of the folder")
expect(failure { try real.open(folder.address + "/Disc%201") }, .other, "a folder is no audio file")
expect(
  failure { try real.list(folder.address, maxDepth: 8, maxEntries: 2, ignoreDeeper: false) },
  .limitExceeded, "too many files")
expect(
  failure { try real.list(folder.address, maxDepth: 0, maxEntries: 9, ignoreDeeper: false) },
  .limitExceeded, "too deep")
expect(
  try real.list(folder.address, maxDepth: 0, maxEntries: 9, ignoreDeeper: true).map { $0.path },
  ["03.mp3", "Disc 1", "cover.jpg"], "deeper levels ignored on request")

// A player's list.
func paths(_ files: [LinkedDocuments.Playable]) -> [String?] { files.map { try? $0.get() } }
func failures(_ files: [LinkedDocuments.Playable]) -> [LinkedDocumentFailure?] {
  files.map { file in failure { try file.get() } }
}
let parts = real.hold([listed[2].address, listed[3].address, folder.address + "/gone.mp3"])
expect(
  try paths(parts.files).map { try $0.map { try String(contentsOfFile: $0, encoding: .utf8) } },
  ["one", "two", nil], "the player gets each file where it is")
expect(failures(parts.files)[2], .notFound, "and learns which one is gone")
real.close(parts.handle)
expect(
  failures(real.hold([listed[0].address, folder.address, "content://a", "/etc/hosts"]).files),
  [.notDownloaded, .other, .revoked, .revoked], "what a player is refused")
expect(listed.map { $0.isDownloaded }, [false, true, true, true, true], "which are only in iCloud")

// A damaged entry is no entry.
try Data("junk".utf8).write(
  to: store.folder.appendingPathComponent("\(String(folder.address.dropFirst(9))).plist"))
expect(real.grants().count, 0, "a damaged bookmark is not kept access")
expect(failure { try real.info(folder.address) }, .revoked, "it reads as removed access")

// MARK: Every access is given back

/// Counts access per path; its bookmarks are paths, looked up in `moved` first.
final class CountingSystem: BookmarkSystem {
  var active = 0
  var begun = 0
  var negative = false
  var grants = true
  var stale = false
  var made = 0
  var downloaded = true
  var refusesBookmark = false
  var resolveError: Error?

  func bookmark(for url: URL) throws -> Data {
    if refusesBookmark { throw CocoaError(.fileReadNoPermission) }
    made += 1
    return Data("\(made)|\(url.path)".utf8)
  }

  func resolve(_ bookmark: Data) throws -> (url: URL, isStale: Bool) {
    if let error = resolveError { throw error }
    let text = String(decoding: bookmark, as: UTF8.self)
    return (URL(fileURLWithPath: String(text.split(separator: "|")[1])), stale)
  }

  func beginAccess(_ url: URL) -> Bool {
    if grants {
      active += 1
      begun += 1
    }
    return grants
  }

  func endAccess(_ url: URL) {
    active -= 1
    if active < 0 { negative = true }
  }

  func isDownloaded(_ url: URL) -> Bool { downloaded }
}

let system = CountingSystem()
let counted = LinkedDocuments(
  store: BookmarkStore(folder: work.appendingPathComponent("counted")), system: system)
let one = write("Counted/one.mp3")
let kept = try counted.link(one, isFolder: false)
expect(system.active, 0, "linking ends its access")
expect(system.begun, 1, "linking began access")

let open = try counted.open(kept.address)
expect(system.active, 1, "an open file keeps its access")
_ = try counted.info(kept.address)
expect(system.active, 1, "a look at it meanwhile takes nothing away")
counted.close(open.handle)
counted.close(open.handle)
expect(system.active, 0, "closing ends it, once")
expect(fcntl(open.descriptor, F_GETFD), -1, "the descriptor is closed")

system.stale = true
_ = try counted.info(kept.address)
expect(system.made, 2, "a stale bookmark is made again")
let entry = BookmarkStore(folder: work.appendingPathComponent("counted")).all().values.first
expect(entry?.bookmark.first, UInt8(ascii: "2"), "and stored")
expect(counted.grants().map { $0.address }, [kept.address], "under the same address")
system.refusesBookmark = true
expect(failure { try counted.info(kept.address) }, nil, "a refresh that fails changes nothing")
system.stale = false
expect(system.active, 0, "after the refreshes")

expect(failure { try counted.link(one, isFolder: false) }, .revoked, "no bookmark, no link")
expect(counted.grants().count, 1, "nothing is stored for it")
expect(system.active, 0, "after a refused link")
system.refusesBookmark = false

// A player's list: access from `hold` to `close`, whatever happens in between.
let discs = work.appendingPathComponent("Counted/Discs")
_ = write("Counted/Discs/1.mp3")
_ = write("Counted/Discs/2.mp3")
let tree = try counted.link(discs, isFolder: true)
let before = system.begun
let list = counted.hold([kept.address, tree.address + "/1.mp3", tree.address + "/2.mp3"])
expect(list.files.count, 3, "an answer for each file")
expect(paths(list.files).contains(nil), false, "all can be played")
expect(system.begun - before, 2, "access is begun once for each picked item")
expect(system.active, 2, "and kept while the player has the list")
let next = counted.hold([kept.address])
expect(system.active, 3, "the next list has its own access")
try counted.release(tree.address)
expect(system.active, 3, "a book that is deleted keeps it until the player lets go")
counted.close(list.handle)
counted.close(list.handle)
expect(system.active, 1, "closing one list ends its access once, and not the other's")
counted.close(next.handle)
expect(system.active, 0, "after the player")
expect(counted.heldCount, 0, "and nothing is left open")
let none = counted.hold([tree.address + "/1.mp3", "bookmark:x"])
expect(failures(none.files), [.revoked, .revoked], "a released folder cannot be played")
expect(system.active, 0, "nothing is held for it")
counted.close(none.handle)
var owner: LinkedDocuments? = LinkedDocuments(
  store: BookmarkStore(folder: work.appendingPathComponent("counted")), system: system)
_ = owner?.hold([kept.address])
expect(system.active, 1, "a list that nobody closes")
owner = nil
expect(system.active, 0, "ends with its owner")

system.downloaded = false
expect(try counted.info(kept.address).isDownloaded, false, "only in iCloud: said so")
let cloud = counted.hold([kept.address])
expect(failures(cloud.files), [.notDownloaded], "only in iCloud: not played, so not downloaded")
counted.close(cloud.handle)
expect(failure { try counted.open(kept.address) }, .notDownloaded, "only in iCloud: not opened")
expect(failure { try counted.info(kept.address) }, nil, "only in iCloud: still there")
expect(system.active, 0, "after a file that is only in iCloud")
system.downloaded = true

chmod(one.path, 0)
expect(failure { try counted.open(kept.address) }, .revoked, "the system refuses to open it")
expect(system.active, 0, "after a refused open")
chmod(one.path, 0o600)

for (error, want) in [
  (CocoaError(.fileNoSuchFile), LinkedDocumentFailure.notFound),
  (CocoaError(.fileReadNoPermission), .revoked), (CocoaError(.fileReadCorruptFile), .revoked),
  (CocoaError(.fileReadUnknown), .other),
] {
  system.resolveError = error
  expect(failure { try counted.open(kept.address) }, want, "a bookmark that fails: \(want)")
}
system.resolveError = nil
try files.removeItem(at: one)
expect(failure { try counted.open(kept.address) }, .notFound, "deleted")
expect(failure { try counted.verify(kept.address) }, .notFound, "deleted, verified")
expect(failure { try counted.open(kept.address + "/x") }, .notFound, "nothing below a file")
expect(system.active, 0, "after every failure")

system.grants = false
let two = try counted.link(write("Counted/two.mp3"), isFolder: false)
let free = try counted.open(two.address)
counted.close(free.handle)
expect(system.negative, false, "access that was not needed is not ended")

for kind in [
  LinkedDocumentFailure.revoked, .notFound, .notDownloaded, .limitExceeded, .other,
] {
  expect(kind.message.contains("/"), false, "a message holds no path")
}

if failures.isEmpty {
  print("linked documents: \(checks) checks: PASS")
} else {
  failures.forEach { print("FAIL \($0)") }
  print("linked documents: \(failures.count) of \(checks) checks: FAIL")
  exit(1)
}

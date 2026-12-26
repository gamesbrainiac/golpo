import Foundation

// The Foundation-only parts of the download Live Activity, compiled for the
// Mac and run without a simulator (`make test-ios-rules`, script `run.sh`
// next to this file): state to words, percent, what a state refuses, and the
// availability decision. Exit status 0 when every check passes.

var failures: [String] = []
var checks = 0

func expect<T: Equatable>(_ got: T, _ want: T, _ what: String) {
  checks += 1
  if got != want { failures.append("\(what): wanted \(want), got \(got)") }
}

let mb: Int64 = 1_000_000

func text(
  _ phase: DownloadActivityState.Phase, done: Int64 = 210 * mb, total: Int64 = 500 * mb,
  left: Int? = 720, queued: Int = 2, stale: Bool = false
) -> DownloadActivityText {
  DownloadActivityText(
    state: DownloadActivityState(
      title: "Dracula", phase: phase, bytesDone: done, totalBytes: total, secondsLeft: left,
      queued: queued), stale: stale)
}

// MARK: State to words

let downloading = text(.downloading)
expect(downloading.status, "Downloading", "status")
expect(downloading.percent, "42%", "percent")
expect(downloading.detail, "210 MB of 500 MB · 12 min left", "detail")
expect(downloading.queued, "2 queued", "queued")
expect(
  downloading.spoken,
  "Downloading, Dracula, 42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued",
  "spoken")
expect(text(.downloading, queued: 0).queued, nil, "nothing queued, nothing said")
expect(text(.downloading, left: nil).detail, "210 MB of 500 MB", "no estimate, no time left")
expect(text(.downloading, stale: true).detail, "210 MB of 500 MB", "stale: no time left")
expect(text(.downloading, stale: true).spoken.contains("left"), false, "stale: none spoken")

expect(text(.paused).status, "Paused", "paused status")
expect(text(.paused).detail, "210 MB of 500 MB", "paused: no time left")
expect(
  text(.paused, queued: 0).spoken, "Paused, Dracula, 42 percent, 210 megabytes of 500 megabytes",
  "paused spoken")

expect(text(.needsAttention).status, "Needs attention", "attention status")
expect(text(.needsAttention).detail, "Open Golpo to continue", "attention: fixed words only")
expect(
  text(.needsAttention, queued: 0).spoken, "Needs attention, Dracula, Open Golpo to continue",
  "attention spoken")

expect(text(.finished).status, "Ready to play", "finished status")
expect(text(.finished).percent, "100%", "finished is 100%")
expect(text(.finished, queued: 0).spoken, "Ready to play, Dracula", "finished spoken")
expect(text(.finished, total: 0).detail, "", "finished, size not known")

let unknown = text(.downloading, total: 0, left: nil)
expect(unknown.percent, nil, "size not known: no percent")
expect(unknown.fraction, nil, "size not known: no bar")
expect(unknown.detail, "210 MB so far", "size not known: bytes so far")

// The cases of `downloads_text.dart` (`size`, `timeLeft`, `timeLeftSpoken`).
for (bytes, want) in [
  (0, "0 KB"), (1, "1 KB"), (800_000, "800 KB"), (12_500_000, "12.5 MB"), (126 * mb, "126 MB"),
  (1_500 * mb, "1.5 GB"), (2_000 * mb, "2 GB"),
] as [(Int64, String)] {
  expect(DownloadActivityText.size(bytes), want, "size \(bytes)")
}
for (seconds, want, spoken) in [
  (0, "Less than a minute left", "less than a minute left"), (1, "1 min left", "1 minute left"),
  (720, "12 min left", "12 minutes left"), (3600, "1 h left", "1 hour left"),
  (3900, "1 h 5 min left", "1 hour 5 minutes left"),
] {
  let t = text(.downloading, left: seconds)
  expect(t.timeLeft, want, "time left \(seconds)")
  expect(t.spoken.contains(spoken), true, "time left \(seconds) spoken")
}
expect(
  text(.downloading, done: mb, total: 1_000 * mb).spoken.contains("1 megabyte of 1 gigabyte"),
  true, "one of a unit is spoken in the singular")

// MARK: Spoken label and value (SRD-330)

expect(downloading.spokenLabel, "Downloading, Dracula", "label names status and title")
expect(
  downloading.spokenValue, "42 percent, 210 megabytes of 500 megabytes, 12 minutes left, 2 queued",
  "value says the progress in words")
expect(text(.finished, queued: 0).spokenValue, "", "finished: no value")
expect(text(.finished, queued: 0).spoken, "Ready to play, Dracula", "finished: label alone")
expect(
  text(.needsAttention, queued: 0).spokenValue, "Open Golpo to continue", "attention value")
// Whatever the state, no spoken text holds a bare number as a percent sign or a unit letters.
for phase in DownloadActivityState.Phase.allCases {
  let t = text(phase)
  for said in [t.spokenLabel, t.spokenValue, t.spoken] {
    expect(said.contains("%") || said.contains(" MB") || said.contains(" GB"), false, "\(phase) spoken '\(said)'")
  }
}
// Every text of every phase for a hostile title is clean: nothing from the title but its words.
let hostileState = DownloadActivityState(
  title: "Dracula\n\u{202E}https://cdn.example/x?token=SENTINEL /var/mobile/SENTINEL/p a@b.com",
  phase: .downloading, bytesDone: 5, totalBytes: 10, secondsLeft: 60, queued: 1)
for phase in DownloadActivityState.Phase.allCases {
  let t = DownloadActivityText(
    state: DownloadActivityState(
      title: hostileState.title, phase: phase, bytesDone: 5, totalBytes: 10, secondsLeft: 60, queued: 1))
  for said in [t.status, t.detail, t.spoken, t.spokenLabel, t.spokenValue, t.queued ?? "", t.percent ?? ""] {
    for bad in ["SENTINEL", "example", "/var", "@", "://", "\u{202E}", "\n"] {
      expect(said.contains(bad), false, "\(phase): '\(bad)' in '\(said)'")
    }
  }
}
expect(hostileState.title, "Dracula", "the hostile title is only its own word")

// MARK: Percent and limits

func percent(_ done: Int64, _ total: Int64) -> Int? {
  DownloadActivityState(title: "a", phase: .downloading, bytesDone: done, totalBytes: total).percent
}
expect(percent(999, 1000), 99, "rounded down")
expect(percent(29, 100), 29, "no floating point loss")
expect(percent(-5, 100), 0, "negative bytes")
expect(percent(200, 100), 100, "more than the total")
expect(percent(5, -1), nil, "negative total")
expect(percent(Int64.max, Int64.max), 100, "no overflow")
let wild = DownloadActivityState(
  title: "a", phase: .downloading, secondsLeft: -3, queued: Int.max)
expect(wild.secondsLeft, 0, "negative time left")
expect(wild.queued, DownloadActivityState.maxQueued, "queue limit")

// MARK: Titles

for (title, want) in [
  ("Dracula", "Dracula"),
  ("The key to Rebecca: a novel", "The key to Rebecca: a novel"),
  ("AC/DC & me?", "AC/DC & me?"),
  ("Dracula https://cdn.example/x.mp3?sig=abc", "Dracula"),
  ("www.example.com Dracula", "Dracula"),
  ("Dracula token=abc123", "Dracula"),
  ("Dracula\n\u{202E}Two\t", "Dracula Two"),
  ("https://cdn.example/x", "Audiobook"),
  ("   ", "Audiobook"),
  // SRD-330: an address, a host, an e-mail or a path in a title never shows.
  ("Dracula cdn.example.com/a/b", "Dracula"),
  ("tb-cdn.st", "Audiobook"),
  ("192.168.1.5:8080", "Audiobook"),
  ("Dracula me@example.com", "Dracula"),
  ("/var/mobile/Containers/x/part", "Audiobook"),
  ("Dracula ~/Library/x", "Dracula"),
  ("Mr.Hyde", "Mr.Hyde"),
  ("Vol.2: The End", "Vol.2: The End"),
  ("Drac\u{202E}ula", "Dracula"),
] {
  expect(DownloadActivityState.safeTitle(title), want, "title \(title.debugDescription)")
}
// A very long "word" is cut before the address patterns look at it, never stalls them.
for slow in [String(repeating: "a", count: 5000), String(repeating: "ab.", count: 2000)] {
  expect(DownloadActivityState.safeTitle(slow).unicodeScalars.count <= 200, true, "long word is cut")
}
let long = DownloadActivityState.safeTitle(String(repeating: "é", count: 500))
expect(long.unicodeScalars.count, DownloadActivityState.maxTitleLength, "a long title is cut")
expect(long.hasSuffix("…"), true, "a cut title ends with an ellipsis")

let biggest = DownloadActivityState(
  title: String(repeating: "😀", count: 500), phase: .needsAttention, bytesDone: .max,
  totalBytes: .max, secondsLeft: .max, queued: .max)
let encoded = try JSONEncoder().encode(biggest)
expect(encoded.count < 4096, true, "the largest state fits ActivityKit's 4 KB")
expect(
  try JSONDecoder().decode(DownloadActivityState.self, from: encoded), biggest, "round trip")

// MARK: The map Dart sends

let map: [String: Any] = [
  "title": "Dracula", "phase": "downloading", "bytesDone": 210 * mb, "totalBytes": 500 * mb,
  "secondsLeft": 720, "queued": 2, "url": "https://cdn.example/x", "reason": "secret",
]
let read = DownloadActivityState(channel: map)
expect(read, downloading.state, "the map is read, unknown keys ignored")
let json = String(data: try JSONEncoder().encode(read), encoding: .utf8)!
expect(json.contains("example") || json.contains("secret"), false, "unknown keys are not kept")
for phase in ["preparing", "", "DOWNLOADING"] {
  expect(
    DownloadActivityState(channel: ["title": "Dracula", "phase": phase]), nil, "phase '\(phase)'")
}
expect(DownloadActivityState(channel: ["phase": "paused"]), nil, "no title")
expect(
  DownloadActivityState(channel: ["title": "Dracula", "phase": "paused", "secondsLeft": NSNull()]),
  DownloadActivityState(title: "Dracula", phase: .paused), "only title and phase are needed")

// MARK: Availability

typealias A = LiveActivityAvailability
expect(A.decide(extensionPresent: true, activitiesEnabled: true), .available, "available")
expect(A.decide(extensionPresent: true, activitiesEnabled: false), .disabled, "turned off")
expect(A.decide(extensionPresent: false, activitiesEnabled: true), .extensionMissing, "removed")
expect(A.decide(extensionPresent: false, activitiesEnabled: false), .extensionMissing, "both")
let plugIns = FileManager.default.temporaryDirectory
  .appendingPathComponent("golpo-live-activity-\(UUID().uuidString)")
expect(A.extensionPresent(in: nil), false, "no PlugIns folder")
expect(A.extensionPresent(in: plugIns), false, "empty PlugIns folder")
let appex = plugIns.appendingPathComponent("GolpoDownloadsActivity.appex")
try FileManager.default.createDirectory(at: appex, withIntermediateDirectories: true)
expect(A.extensionPresent(in: plugIns), false, "an empty extension folder is not an extension")
try FileManager.default.createDirectory(
  at: plugIns.appendingPathComponent("Other.appex"), withIntermediateDirectories: true)
FileManager.default.createFile(
  atPath: plugIns.appendingPathComponent("Other.appex/Info.plist").path, contents: Data())
expect(A.extensionPresent(in: plugIns), false, "another extension is not ours")
FileManager.default.createFile(atPath: appex.appendingPathComponent("Info.plist").path, contents: Data())
expect(A.extensionPresent(in: plugIns), true, "extension in PlugIns")
try FileManager.default.removeItem(at: plugIns)

// MARK: The channel messages (`golpo/live_activity`)

typealias C = LiveActivityCall
let sent: [String: Any] = [
  "title": "Dracula", "phase": "downloading", "bytesDone": 210 * mb, "totalBytes": 500 * mb,
  "secondsLeft": 720, "queued": 2,
]
expect(C.parse(method: "availability", arguments: nil), C.availability, "availability")
expect(C.parse(method: "start", arguments: sent), C.start(downloading.state), "start")
expect(C.parse(method: "update", arguments: sent), C.update(downloading.state), "update")
expect(C.parse(method: "start", arguments: nil), nil, "start without a state")
expect(C.parse(method: "update", arguments: ["title": "Dracula"]), nil, "update without a phase")
expect(
  C.parse(method: "update", arguments: ["title": "Dracula", "phase": "preparing"]), nil,
  "no activity for a preparing download")
expect(C.parse(method: "show", arguments: sent), nil, "unknown method")
expect(C.parse(method: "end", arguments: nil), C.end(nil), "end at once")
expect(C.parse(method: "end", arguments: ["state": nil as Any?]), C.end(nil), "end, state null")
let finished: [String: Any] = ["title": "Dracula", "phase": "finished", "bytesDone": 5, "totalBytes": 5]
expect(
  C.parse(method: "end", arguments: ["state": finished]),
  C.end(DownloadActivityState(title: "Dracula", phase: .finished, bytesDone: 5, totalBytes: 5)),
  "end after showing the last title")
expect(
  C.parse(method: "end", arguments: ["state": ["title": "x", "phase": "bogus"]]), C.end(nil),
  "end with an unreadable state still ends")
// Nothing but the state's own fields is read: an address, a provider key, a token or a path in
// the map (or in the title's words) never reaches the lock screen.
var leaky = sent
leaky["url"] = "https://cdn.example/secret.mp3?token=abc"
leaky["providerKey"] = "premiumize-key-123"
leaky["path"] = "/var/mobile/Containers/part"
leaky["title"] = "Dracula https://cdn.example/x.mp3?sig=abc"
if case .start(let state)? = C.parse(method: "start", arguments: leaky) {
  let shown = String(data: try JSONEncoder().encode(state), encoding: .utf8)!
  for bad in ["cdn.example", "token", "premiumize", "/var/mobile", "sig="] {
    expect(shown.contains(bad), false, "'\(bad)' does not reach the activity")
  }
  expect(state.title, "Dracula", "the link is dropped from the title")
} else {
  failures.append("a map with extra keys is still read")
}
expect(LiveActivityUpdateResult.updated.wire, "updated", "wire updated")
expect(LiveActivityUpdateResult.gone.wire, "gone", "wire gone")
expect(LiveActivityUpdateResult.dismissed.wire, "dismissed", "wire dismissed")
expect(A.available.wire, "available", "wire available")
expect(A.disabled.wire, "disabled", "wire disabled")
expect(A.extensionMissing.wire, "unsupported", "no extension counts as unsupported")

// MARK: Presentations (task 3.31)

typealias Cmd = DownloadActivityCommand
typealias Action = DownloadActivityAction

func presentation(
  _ phase: DownloadActivityState.Phase, os: Int, entry: String? = "entry-1", title: String = "Dracula",
  stale: Bool = false, total: Int64 = 500 * mb
) -> DownloadActivityPresentation {
  DownloadActivityPresentation(
    text: DownloadActivityText(
      state: DownloadActivityState(
        title: title, phase: phase, bytesDone: 320 * mb, totalBytes: total, secondsLeft: 600,
        queued: 2, entryId: entry), stale: stale),
    osMajorVersion: os)
}

// Which buttons, in which state, on which iOS version.
let wantedButtons: [DownloadActivityState.Phase: [Action]] = [
  .downloading: [.pause, .cancel], .paused: [.resume, .cancel], .needsAttention: [],
  .finished: [.play],
]
for (phase, want) in wantedButtons {
  expect(presentation(phase, os: 17).actions, want, "iOS 17 \(phase) buttons")
  expect(presentation(phase, os: 18).actions, want, "iOS 18 \(phase) buttons")
  expect(presentation(phase, os: 16).actions, [], "iOS 16.x \(phase): no buttons")
  expect(presentation(phase, os: 16).actionsHint, nil, "iOS 16.x \(phase): no actions announced")
  expect(presentation(phase, os: 17, entry: nil).actions, [], "\(phase): no entry, no buttons")
}
expect(presentation(.downloading, os: 17, entry: "../x").actions, [], "a bad entry id: no buttons")
expect(presentation(.downloading, os: 16).buttonsAvailable, false, "16 has no buttons")
expect(presentation(.downloading, os: 17).buttonsAvailable, true, "17 has buttons")

// Labels name the title; the same words in the hint VoiceOver reads for the whole activity.
let dl = presentation(.downloading, os: 17)
expect(dl.label(for: .pause), "Pause Dracula", "pause label")
expect(dl.label(for: .cancel), "Cancel Dracula", "cancel label")
expect(presentation(.paused, os: 17).label(for: .resume), "Resume Dracula", "resume label")
expect(presentation(.finished, os: 17).label(for: .play), "Play Dracula", "play label")
expect(dl.actionsHint, "Actions: Pause Dracula, Cancel Dracula", "actions announced")
for phase in DownloadActivityState.Phase.allCases {
  let p = presentation(phase, os: 17)
  for action in p.actions {
    expect(p.label(for: action).hasSuffix(" Dracula"), true, "\(phase) \(action): label names the title")
    expect(p.hint(for: action).isEmpty, false, "\(phase) \(action): has a hint")
  }
}
// The title in a label is the filtered one.
expect(
  presentation(.downloading, os: 17, title: "Dracula https://cdn.example/x?token=1").label(for: .pause),
  "Pause Dracula", "a link in the title never reaches a label")
expect(
  presentation(.downloading, os: 17).actionsHint?.contains("entry-1"), false, "the id is never spoken")

// A press carries the entry that was drawn; Cancel only asks.
expect(dl.command(for: .pause), Cmd(kind: .pause, entryId: "entry-1"), "pause command")
expect(dl.command(for: .cancel), Cmd(kind: .confirmCancel, entryId: "entry-1"), "cancel only asks")
expect(Action.cancel.commandKind == .confirmCancel, true, "cancel never maps to a cancelling command")
expect(dl.command(for: .play), nil, "no play while downloading")
expect(dl.command(for: .resume), nil, "no resume while downloading")
expect(presentation(.downloading, os: 16).command(for: .pause), nil, "no command on iOS 16")
expect(presentation(.finished, os: 17).command(for: .play), Cmd(kind: .play, entryId: "entry-1"), "play command")
expect(Action.cancel.opensApp && Action.play.opensApp, true, "cancel and play open the app")
expect(Action.pause.opensApp || Action.resume.opensApp, false, "pause and resume do not")

// Compact and minimal: the percent is beside the ring only while downloading with a known size.
expect(presentation(.downloading, os: 17).compactPercent, "64%", "compact: 64%")
expect(presentation(.downloading, os: 16).compactPercent, "64%", "compact is the same on iOS 16")
expect(presentation(.downloading, os: 17, total: 0).compactPercent, nil, "unknown size: no percent")
expect(presentation(.paused, os: 17).compactPercent, nil, "paused: the ring carries a sign instead")
expect(presentation(.finished, os: 17).compactPercent, nil, "finished: a check mark")

// Words in the expanded presentation: title, queued, bar, bytes, time left.
let ex = presentation(.downloading, os: 17).text
expect(ex.state.title, "Dracula", "expanded title")
expect(ex.queued, "2 queued", "expanded queued")
expect(ex.fraction, 0.64, "expanded bar")
expect(ex.detail, "320 MB of 500 MB · 10 min left", "expanded bytes and time left")

// The finished state: "ready to play", an alert that expands the island, a brief stay.
expect(presentation(.finished, os: 17).finishedAlert?.title, "Ready to play", "finished alert title")
expect(presentation(.finished, os: 17).finishedAlert?.body, "Dracula", "finished alert body")
expect(presentation(.downloading, os: 17).finishedAlert == nil, true, "no alert while downloading")
expect(DownloadActivityPresentation.finishedLinger, 5, "the finished state stays 5 seconds")
expect(DownloadActivityPresentation.firstVersionWithButtons, 17, "buttons from iOS 17")

// The tap on the activity (task 3.47): exactly one address, nothing else.
expect(DownloadActivityLink.address, "golpo-activity://downloads", "the fixed address")
expect(DownloadActivityLink.isOpenDownloads(DownloadActivityLink.url), true, "the address is accepted")
for bad in [
  "golpo-activity://downloads/", "golpo-activity://downloads?x=1", "golpo-activity://downloads#a",
  "golpo-activity://downloads/x", "golpo-activity://downloads:80", "golpo-activity://u@downloads",
  "golpo-activity://Downloads", "GOLPO-ACTIVITY://downloads", "golpo-activity:///downloads",
  "golpo-activity://player/b1", "golpo://downloads", "golpo-plugin://callback", "https://downloads",
  "file:///downloads", "golpo-activity://downloads ",
] {
  expect(URL(string: bad).map(DownloadActivityLink.isOpenDownloads) ?? false, false, "'\(bad)' is not the address")
}
let ours = DownloadActivityLink.url
let book = URL(string: "file:///private/var/mobile/Book.m4b")!
let cb = URL(string: "golpo-plugin://callback?code=1")!
expect(DownloadActivityLink.decide([ours]).opensDownloads, true, "a tap opens Downloads")
expect(DownloadActivityLink.decide([ours]).keepFromFlutter, true, "ours alone is kept from Flutter")
expect(DownloadActivityLink.decide([book]).opensDownloads, false, "a file opens nothing here")
expect(DownloadActivityLink.decide([book]).keepFromFlutter, false, "a file goes on as before")
expect(DownloadActivityLink.decide([cb]).keepFromFlutter, false, "another link goes on as before")
expect(DownloadActivityLink.decide([]).opensDownloads, false, "no URL, nothing")
expect(DownloadActivityLink.decide([ours, book]).opensDownloads, true, "mixed: still opens Downloads")
expect(DownloadActivityLink.decide([ours, book]).keepFromFlutter, false, "mixed: Flutter still gets them")
// A cold start: the command waits in the hub until Dart takes it.
let cold = DownloadActivityCommandHub()
cold.submit(Cmd(kind: .openDownloads, entryId: nil)!)
expect(cold.attach { _ in }, [Cmd(kind: .openDownloads, entryId: nil)!], "cold start: kept for Dart")

// Commands: ids are validated, the same rule as Dart's.
for good in ["a", "entry-1", "A_b-9", String(repeating: "x", count: 64)] {
  expect(Cmd.isValidEntryId(good), true, "id '\(good.prefix(8))' is valid")
}
for bad in ["", " ", "a b", "a/b", "../x", "a.b", "é", "a\nb", String(repeating: "x", count: 65), "a;b", "pending:1"] {
  expect(Cmd.isValidEntryId(bad), false, "id '\(bad.prefix(8))' is refused")
}
expect(Cmd(kind: .pause, entryId: nil) == nil, true, "pause needs an entry")
expect(Cmd(kind: .play, entryId: "a b") == nil, true, "play needs a good id")
expect(Cmd(kind: .openDownloads, entryId: "x")?.entryId, nil, "openDownloads drops an id")
expect(Cmd(kind: .confirmCancel, entryId: "e1")?.wire["command"] as? String, "confirmCancel", "wire command")
expect(Cmd(kind: .confirmCancel, entryId: "e1")?.wire["entryId"] as? String, "e1", "wire entry")
expect(DownloadActivityState(title: "A", phase: .downloading, entryId: "a/b").entryId, nil, "state drops a bad id")
expect(
  DownloadActivityState(channel: ["title": "A", "phase": "downloading", "entryId": "e-1"])?.entryId, "e-1",
  "state reads the id from the channel")
expect(
  DownloadActivityState(channel: ["title": "A", "phase": "downloading", "entryId": 5])?.entryId, nil,
  "a non-text id is dropped")
if case .start(let withId)? = C.parse(method: "start", arguments: ["title": "A", "phase": "paused", "entryId": "e9"]) {
  expect(withId.entryId, "e9", "start carries the entry id")
} else {
  failures.append("start with an entry id is read")
}
expect(C.parse(method: "takeCommands", arguments: nil) == .takeCommands, true, "takeCommands is a call")

// The hub keeps commands until Dart listens, oldest dropped past its limit, then forwards.
let hub = DownloadActivityCommandHub()
for i in 0..<12 { hub.submit(Cmd(kind: .pause, entryId: "e\(i)")!) }
var forwarded: [Cmd] = []
let kept = hub.attach { forwarded.append($0) }
expect(kept.count, DownloadActivityCommandHub.limit, "the hub keeps at most its limit")
expect(kept.first?.entryId, "e4", "the oldest are dropped")
expect(kept.last?.entryId, "e11", "the newest is kept")
hub.submit(Cmd(kind: .play, entryId: "z")!)
expect(forwarded, [Cmd(kind: .play, entryId: "z")!], "after attach commands go straight through")
expect(hub.attach { _ in }.isEmpty, true, "kept commands are taken once")
hub.detach()
hub.submit(Cmd(kind: .resume, entryId: "r")!)
expect(hub.attach { _ in }.count, 1, "after detach commands are kept again")

if failures.isEmpty {
  print("live activity: PASS (\(checks) checks)")
} else {
  failures.forEach { print("  \($0)") }
  print("live activity: FAIL (\(failures.count) of \(checks) checks)")
  exit(1)
}

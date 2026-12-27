import AVFoundation

/// One of the transcribers of iOS 26, as a stand-in that notes what is asked of it.
final class StandInAnalyzer: AnalyzerSystem {
  let name: String
  init(_ name: String = "stand-in") { self.name = name }
  var isAvailable = true
  var known: Set<String> = ["en-US", "en-GB", "de-DE", "de-CH", "nl-NL"]
  var here: [String] = []
  var held: [String] = []
  var reservedLimit = 5
  var offline = false
  /// Installed by name, without a model; and whether a download brings it.
  var hollow: Set<String> = []
  var cures = false
  var refuses = false
  var log: [String] = []
  /// Runs instead of a recognition.
  var onRecognise: () async throws -> [SpokenWord] = { [] }

  func supported(_ language: String) async -> String? { known.contains(language) ? language : nil }
  func installed() async -> [String] { here }
  func format(_ language: String) async -> AVAudioFormat? {
    here.contains(language) && !hollow.contains(language)
      ? AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1) : nil
  }
  func status(_ language: String) async -> String { "supported" }
  func reserved() async -> [String] { held }
  func reserve(_ language: String) async throws {
    log.append("reserve \(language)")
    if refuses { throw SpeechWindowFailure.failed }
    if held.count >= reservedLimit { throw SpeechWindowFailure.failed }
    held.append(language)
  }
  func release(_ language: String) async {
    log.append("release \(language)")
    held.removeAll { $0 == language }
  }
  func download(_ language: String) async throws -> Bool {
    log.append("download \(language)")
    if offline { throw URLError(.notConnectedToInternet) }
    if cures { hollow.remove(language) }
    if here.contains(language) { return false }
    here.append(language)
    return true
  }
  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    log.append("recognise \(language)")
    return try await onRecognise()
  }
}

let noAudio: SpeechAudio = { _ in throw SpeechWindowFailure.audioUnreadable }

func failure(_ body: () async throws -> [SpokenWord]) async -> SpeechWindowFailure? {
  do {
    _ = try await body()
    return nil
  } catch { return error as? SpeechWindowFailure }
}

func checkLanguages() async {
  for (name, full) in [
    "en": "en-US", "en-GB": "en-GB", "en_GB": "en-GB", "de": "de-DE", "zh-Hant": "zh-TW",
    "zh-Hans": "zh-CN", "und": "", "": "",
  ] {
    expect(SpokenLanguage(name).withRegion, full, "the full name of \"\(name)\"")
  }
  expect(SpokenLanguage("en").isSame(as: "en-GB"), true, "English is English")
  expect(SpokenLanguage("zh-Hans").isSame(as: "zh-TW"), false, "two scripts are two languages")

  let system = StandInAnalyzer()
  let engine = AnalyzerEngine(system: system)

  expect(await engine.support("la"), .languageUnsupported, "an unknown language")
  expect(await engine.support("en-GB"), .needsDownload, "a language whose data is missing")
  system.here = ["en-GB"]
  expect(await engine.support("en-GB"), .ready, "installed, although not reserved")
  expect(await engine.support("en"), .ready, "any installed region will do for a plain \"en\"")
  expect(await engine.support("en-US"), .needsDownload, "a named region is taken at its word")
  system.isAvailable = false
  expect(await engine.support("en-GB"), .deviceUnsupported, "a device without this transcriber")
  system.isAvailable = true
  expect(system.log, [], "asking loads and reserves nothing")

  _ = try? await engine.recognise("en-GB", noAudio)
  expect(system.log, ["reserve en-GB", "recognise en-GB"], "installed data is reserved unasked")
  system.log = []
  system.held = ["a", "b", "c", "d", "e"]
  _ = try? await engine.recognise("en-GB", noAudio)
  expect(system.log, ["recognise en-GB"], "at the limit a recognition gives up no language")

  system.log = []
  system.held = ["en-GB", "nl-NL", "fr-FR", "es-ES", "it-IT"]
  _ = await engine.prepare("de", languagesInUse: ["en", "de", "fr-CA"])
  expect(
    system.log, ["release nl-NL", "reserve de-DE", "download de-DE"],
    "at the limit one that no text uses is given back")
  expect(await engine.support("de"), .ready, "ready after the download")

  expect(
    AnalyzerEngine.toRelease(reserved: ["en-US"], wanted: "de-DE", inUse: ["en"], limit: 1), nil,
    "a language in use is never given back")
  expect(
    AnalyzerEngine.toRelease(reserved: ["en-US"], wanted: "en-US", inUse: [], limit: 1), nil,
    "nor the wanted one")

  system.here = []
  system.offline = true
  expect(
    await engine.prepare("de", languagesInUse: ["de"])?.cause, "download NSURLErrorDomain -1009",
    "offline: why it failed")
  expect(await engine.support("de"), .needsDownload, "offline the data is still missing")
}

/// Installed, but the system has no model for it (seen in a simulator on 2026-12-27).
func checkMissingModel() async {
  let system = StandInAnalyzer()
  let engine = AnalyzerEngine(system: system)
  system.here = ["en-US"]
  system.hollow = ["en-US"]
  expect(await engine.support("en-US"), .needsDownload, "installed without a format is not ready")
  expect(await engine.isStuck("en-US"), true, "and is known as such")
  expect(await engine.isStuck("de-DE"), false, "a language that was never loaded is not")
  expect(system.log, [], "asking for the format loads and reserves nothing")

  system.offline = true
  expect(await engine.prepare("en-US", languagesInUse: []) != nil, true, "a failed prepare")
  expect(await engine.support("en-US"), .needsDownload, "may be tried again")
  system.offline = false
  expect(await engine.prepare("en-US", languagesInUse: []), nil, "a prepare without an error")
  expect(await engine.support("en-US"), .languageUnsupported, "and no format: not asked again")
  expect(await engine.support("de-DE"), .needsDownload, "another language still is")
  let facts = await engine.facts("en")
  expect(
    facts,
    [
      "system": "stand-in", "available": "yes", "language": "en-US", "status": "supported",
      "installed": "yes", "format": "none", "reserved": "1", "limit": "5", "reserve": "held",
      "download": "nothing-to-load",
    ], "the facts")
  expect(
    await AnalyzerEngine(system: system).support("en-US"), .needsDownload,
    "the next start of the app tries again")
  system.hollow = []
  expect(await engine.support("en-US"), .ready, "a model that came later is used")
  expect(await engine.facts("en")["format"], "16000x1", "with its format")

  let cured = StandInAnalyzer()
  cured.here = ["en-US"]
  cured.hollow = ["en-US"]
  cured.cures = true
  let curedEngine = AnalyzerEngine(system: cured)
  expect(await curedEngine.prepare("en-US", languagesInUse: []), nil, "prepare loads the model")
  expect(cured.log, ["reserve en-US", "download en-US"], "by reserving and loading")
  expect(await curedEngine.support("en-US"), .ready, "a format after prepare")

  // Every place is taken by a language in use.
  let full = StandInAnalyzer()
  full.here = ["en-US"]
  full.hollow = ["en-US"]
  full.held = ["de-DE"]
  full.reservedLimit = 1
  let fullEngine = AnalyzerEngine(system: full)
  let refused = await fullEngine.prepare("en-US", languagesInUse: ["de", "en"])
  expect(refused?.cause.hasPrefix("reserve "), true, "a refused reservation is told")
  expect(full.log, ["reserve en-US", "download en-US"], "the download is tried all the same")
  expect(await fullEngine.support("en-US"), .needsDownload, "and it may be tried again")
  full.offline = true
  expect(
    await fullEngine.prepare("en-US", languagesInUse: ["de"])?.cause
      .hasSuffix("; download NSURLErrorDomain -1009"), true, "two failures")

  // A recognition that fails after a refused reservation tells both.
  let race = StandInAnalyzer()
  race.here = ["en-US"]
  race.refuses = true
  let raceEngine = AnalyzerEngine(system: race)
  race.onRecognise = { throw URLError(.badURL) }
  do {
    _ = try await raceEngine.recognise("en-US", noAudio)
    expect(true, false, "a failed recognition throws")
  } catch {
    expect(
      (error as? SpeechFailed)?.cause.hasPrefix("NSURLErrorDomain -1000; reserve "), true,
      "why a recognition failed, and the refused reservation")
  }
  race.onRecognise = { throw SpeechWindowFailure.audioUnreadable }
  expect(
    await failure { try await raceEngine.recognise("en-US", noAudio) }, .audioUnreadable,
    "a reason of ours stays")
  race.onRecognise = { [] }
  expect(
    try? await raceEngine.recognise("en-US", noAudio), [], "refused alone is no failure")
}

/// Two transcribers, the first of which has a language without a model.
func checkFallback() async {
  let new = StandInAnalyzer("new")
  let old = StandInAnalyzer("old")
  func engines() -> SpeechEngines {
    SpeechEngines(inOrder: [AnalyzerEngine(system: new), AnalyzerEngine(system: old)])
  }
  old.here = ["en-US"]
  expect(await engines().choose("en-US").engine?.name, "new", "data that can be loaded is loaded")
  new.here = ["en-US"]
  new.hollow = ["en-US"]
  var choice = await engines().choose("en-US")
  expect(choice.engine?.name, "old", "without a model the second is taken")
  expect(choice.support, .ready, "when it is ready")
  old.here = []
  choice = await engines().choose("en-US")
  expect(choice.engine?.name, "new", "a second that is not ready is no help")
  expect(choice.support, .needsDownload, "so the first is prepared")

  let prepared = await engines().prepare("en-US", languagesInUse: [])
  expect(new.log, ["reserve en-US", "download en-US"], "the first was tried")
  expect(old.log, ["reserve en-US", "download en-US"], "then the second, without a new question")
  expect(prepared.support, .ready, "which works")
  expect(prepared.system, "old", "and is named")
  expect(prepared.failed, nil, "no failure")

  old.here = ["en-US"]
  old.hollow = ["en-US"]
  let both = engines()
  expect(
    await both.prepare("en-US", languagesInUse: []).support, .languageUnsupported,
    "neither has a model: the language does not work here")
  new.log = []
  old.log = []
  expect(
    await both.prepare("en-US", languagesInUse: []).support, .languageUnsupported, "asked again")
  expect(new.log + old.log, [], "nothing is loaded again and again")
  expect(await both.facts("en-US").map { $0["system"] }, ["new", "old"], "facts of both")

  new.offline = true
  let offline = await engines().prepare("en-US", languagesInUse: [])
  expect(offline.support, .needsDownload, "offline")
  expect(offline.failed?.cause, "download NSURLErrorDomain -1009", "with its cause")
  expect(offline.system, "new", "and system")
}

func checkEngines() async {
  let new = StandInAnalyzer()
  let old = StandInAnalyzer()
  let engines = SpeechEngines(inOrder: [AnalyzerEngine(system: new), AnalyzerEngine(system: old)])

  new.here = ["en-US"]
  old.here = ["en-US", "nl-NL"]
  _ = try? await engines.recognise("en-US", noAudio)
  expect(new.log.contains("recognise en-US"), true, "the first engine is taken")
  expect(old.log, [], "the second is left alone")

  // The second try after a failure.
  let first = StandInAnalyzer("first")
  let second = StandInAnalyzer("second")
  let two = SpeechEngines(inOrder: [AnalyzerEngine(system: first), AnalyzerEngine(system: second)])
  first.here = ["en-US"]
  second.here = ["en-US"]
  var used: [String] = []
  func again(_ avoiding: String?) async {
    _ = try? await two.recognise("en-US", avoiding: avoiding, using: { used.append($0) }, noAudio)
  }
  await again("first")
  await again("second")
  second.here = []
  await again("first")
  expect(used, ["second", "first", "first"], "another engine, or the same when no other is ready")
  expect(second.log.contains { $0.hasPrefix("download") }, false, "and nothing is loaded for it")

  new.known = ["en-US"]
  expect(await engines.choose("nl-NL").support, .ready, "the second knows a language more")
  new.isAvailable = false
  _ = try? await engines.recognise("en-US", noAudio)
  expect(old.log.contains("recognise en-US"), true, "an older iPhone takes the second")
  expect(await engines.choose("la").support, .languageUnsupported, "no engine knows it")
  old.isAvailable = false
  expect(await engines.choose("en-US").support, .deviceUnsupported, "no engine at all")
  expect(await SpeechEngines(inOrder: []).choose("en").support, .deviceUnsupported, "none exists")

  old.isAvailable = true
  old.here = []
  old.log = []
  expect(
    await failure { try await engines.recognise("nl-NL", noAudio) }, .notReady,
    "a recognition never loads a language")
  expect(old.log, [], "and does not even start")
  expect(await engines.prepare("nl-NL", languagesInUse: []).support, .ready, "prepare loads it")
  old.log = []
  expect(await engines.prepare("nl-NL", languagesInUse: []).support, .ready, "prepare when it is there")
  expect(old.log, [], "has nothing to do")
}

/// What the last answer said about the audio.
@MainActor var lastAudio: AudioFacts?
@MainActor var lastTimes = SpeechTimes()

/// Asks for a window and gives the answer; `then` runs on the main thread right after the request.
@MainActor
func ask(
  _ listener: WindowListener, _ id: Int, _ location: String, then: () -> Void = {}
) async -> SpeechWindowOutcome {
  await withCheckedContinuation { answer in
    let window = SpeechWindow([
      "id": id, "location": location, "startMs": 0, "endMs": 2000, "language": "en-US",
    ])!
    listener.recognise(window) {
      // How long it took to open differs each time.
      lastAudio = $1.audio
      lastAudio?.openMs = nil
      lastTimes = $1.times
      answer.resume(returning: $0)
    }
    then()
  }
}

@MainActor
func checkRequests() async {
  let word = SpokenWord(text: "a", start: 0.1234, end: .infinity, confidence: nil)
  let system = StandInAnalyzer()
  system.here = ["en-US"]
  let documents = LinkedDocuments(
    store: BookmarkStore(folder: work.appendingPathComponent("bookmarks")))
  let files = LinkedFileAccess(documents)
  let book = work.appendingPathComponent("stereo.wav")
  let linked = try! documents.link(book, isFolder: false).address
  let engine = CuttingEngine()
  let listener = WindowListener(engines: SpeechEngines(inOrder: [engine]), files: files)

  engine.answer = { [word] }
  expect(await ask(listener, 1, book.path), .words([word], by: "cutting"), "a copied file")
  expect(await ask(listener, 2, linked), .words([word], by: "cutting"), "a linked file")
  expect(engine.seconds, [2, 2], "both were cut to the window")
  expect(
    lastAudio, AudioFacts(kind: "wav", codec: "lpcm", rate: 44100, channels: 2, ms: 2000, megabytes: 1),
    "with what kind of audio it was")
  expect(lastTimes.cut != nil && lastTimes.recognise != nil, true, "and how long the steps took")
  expect(lastTimes.wait, nil, "nothing was in its way")
  expect(await files.heldCount, 0, "access to the linked file is given back")
  engine.answer = { throw SpeechWindowFailure.failed }
  expect(
    await ask(listener, 3, linked), .failure(.failed, by: "cutting"), "a failed recognition")
  expect(await files.heldCount, 0, "gives access back too")
  engine.answer = { throw URLError(.badURL) }
  expect(
    await ask(listener, 4, linked),
    .failure(.failed, cause: "NSURLErrorDomain -1000", by: "cutting"), "a system error by its code")

  for gone in ["/nowhere/a.mp3", "bookmark:0f8fad5b-d9cb-469f-a165-70867728950e", "bookmark:x"] {
    expect(await ask(listener, 5, gone), .failure(.audioNotOnDevice), "missing \(gone)")
  }

  let text = work.appendingPathComponent("no.mp3")
  expect(
    await ask(listener, 5, text.path),
    .failure(.audioUnreadable, cause: "open-audio 1954115647", by: "cutting"),
    "a file without audio, and why")
  expect(lastAudio, AudioFacts(), "nothing is known about its audio")

  // A file in which the player's time is no moment of the audio.
  let uncertain = work.appendingPathComponent("variable.mp3")
  let linkedUncertain = try! documents.link(uncertain, isFolder: false).address
  engine.seconds = []
  engine.asked = 0
  for location in [uncertain.path, linkedUncertain, linkedUncertain] {
    expect(await ask(listener, 5, location), .failure(.clockUncertain), "a clock not to be trusted")
  }
  expect(engine.asked, 0, "refused before any recognition")
  expect(await files.heldCount, 0, "and access is given back")
  try! FileManager.default.removeItem(at: uncertain)
  expect(
    await ask(listener, 5, uncertain.path), .failure(.clockUncertain), "looked up once for a file")

  // An engine that does not notice the cancel and answers late.
  engine.answer = {
    await withCheckedContinuation { done in
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { done.resume() }
    }
    return [word]
  }
  expect(
    await ask(listener, 6, book.path) { listener.cancel(6) }, .cancelled, "cancelled at once")
  let late = await ask(listener, 7, linked) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { listener.cancel(7) }
  }
  expect(late, .cancelled, "a late result is dropped")
  expect(await files.heldCount, 0, "and access is given back")
  expect(
    await ask(listener, 8, book.path) { listener.cancel(7) }, .words([word], by: "cutting"),
    "a cancel for an older request does not touch a newer one")

  var order: [String] = []
  await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
    for id in 10...12 {
      listener.recognise(
        SpeechWindow([
          "id": id, "location": book.path, "startMs": 0, "endMs": 1000, "language": "en-US",
        ])!
      ) { outcome, facts in
        if id == 12 { expect(facts.times.wait != nil, true, "it says that it had to wait") }
        order.append("\(id) \(outcome == .cancelled ? "cancelled" : "done")")
        if order.count == 3 { done.resume() }
      }
    }
  }
  expect(order.sorted(), ["10 cancelled", "11 cancelled", "12 done"], "only the newest gets through")
  expect(engine.most, 1, "never two at a time")

  let wire = SpeechWindowOutcome.words([word]).wire()["words"] as? [[String: Any]]
  expect(wire?.first?["startMs"] as? Int, 123, "times are whole milliseconds")
  expect(wire?.first?.keys.sorted(), ["startMs", "text"], "unknown values are left out")
  expect(SpeechWindowOutcome.cancelled.wire()["cancelled"] as? Bool, true, "cancelled")
  expect(
    SpeechWindowOutcome.failure(.audioNotOnDevice).wire()["failure"] as? String, "audioNotOnDevice",
    "a reason")
  let failed = SpeechWindowOutcome.failure(.failed, cause: "a 1", by: "b").wire()
  expect(failed as? [String: String], ["failure": "failed", "cause": "a 1", "system": "b"], "why")
  let facts = SpeechWindowOutcome.cancelled.wire(
    SpeechFacts(audio: AudioFacts(kind: "mp4", codec: "aac")))["audio"]
  expect(facts as? [String: String], ["kind": "mp4", "codec": "aac"], "the audio, as far as known")
  let times = SpeechFacts(times: SpeechTimes(wait: 1, cut: 2, recognise: 3))
  expect(
    SpeechWindowOutcome.cancelled.wire(times)["times"] as? [String: Int],
    ["wait": 1, "cut": 2, "recognise": 3], "and the times")
  expect(
    [1_234.5, 456, 96, 7.6, 0.4, .infinity].map { AudioFacts.rough($0) },
    [1200, 460, 96, 8, nil, nil], "size and length in two digits")
  expect(SpeechWindow(["id": 1, "location": "a"]) == nil, true, "an incomplete request is refused")
}

/// The cause of a failure goes into a log: names and numbers, and nothing the system wrote.
func checkCauses() {
  let secret = "the words of the book"
  func texts(_ under: NSError? = nil) -> [String: Any] {
    var info: [String: Any] = [
      NSLocalizedDescriptionKey: secret, NSLocalizedFailureReasonErrorKey: secret,
      NSDebugDescriptionErrorKey: secret, NSFilePathErrorKey: "/\(secret)", "transcript": secret,
    ]
    info[NSUnderlyingErrorKey] = under
    return info
  }
  let deep = NSError(domain: "Deep", code: 3, userInfo: texts())
  let under = NSError(domain: "com.apple.Under", code: -7, userInfo: texts(deep))
  expect(
    SpeechFailed(NSError(domain: "SFSpeechErrorDomain", code: 1, userInfo: texts(under))).cause,
    "SFSpeechErrorDomain 1 < com.apple.Under -7", "a system error and the one under it")
  expect(SpeechFailed(NSError(domain: secret, code: 5)).cause, "other-domain 5", "a domain of words")
  expect(
    SpeechFailed(NSError(domain: String(repeating: "a", count: 81), code: 5)).cause,
    "other-domain 5", "a domain that is too long")
  enum Mine: Error { case first, heard(String) }
  expect(SpeechFailed(Mine.heard(secret)).cause.contains("words"), false, "a Swift error's value")
  expect(SpeechFailed("no-audio-format").cause, "no-audio-format", "a word of ours")
}

/// Cuts the window like a real engine, then answers as told, and counts how many run together.
final class CuttingEngine: SpeechEngine {
  let name = "cutting"
  var answer: () async throws -> [SpokenWord] = { [] }
  var seconds: [Double] = []
  var asked = 0
  private(set) var most = 0
  private var now = 0
  private let lock = NSLock()

  func support(_ language: String) async -> SpeechSupport {
    asked += 1
    return .ready
  }
  func prepare(_ language: String, languagesInUse: Set<String>) async -> SpeechFailed? { nil }
  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    count(1)
    defer { count(-1) }
    let cut = try await audio(formats[0])
    lock.withLock { seconds.append((Double(cut.frameLength) / 16000).rounded()) }
    return try await answer()
  }

  private func count(_ change: Int) {
    lock.withLock {
      now += change
      most = max(most, now)
    }
  }
}

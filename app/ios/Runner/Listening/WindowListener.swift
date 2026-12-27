import AVFoundation

/// Which seconds of which file to recognise, as Dart asks for them.
struct SpeechWindow: Equatable {
  let id: Int
  /// A path, or the `bookmark:` address of a linked file. Never logged.
  let location: String
  let start: Double
  let end: Double
  let language: String
  /// The recogniser that has just failed on this window, by its name; nil on the first try.
  let avoiding: String?

  init?(_ arguments: [String: Any]) {
    guard let id = arguments["id"] as? Int, let location = arguments["location"] as? String,
      let start = arguments["startMs"] as? Int, let end = arguments["endMs"] as? Int,
      let language = arguments["language"] as? String
    else { return nil }
    self.id = id
    self.location = location
    self.start = Double(start) / 1000
    self.end = Double(end) / 1000
    self.language = language
    avoiding = arguments["avoiding"] as? String
  }
}

/// How a request ended.
enum SpeechWindowOutcome: Equatable {
  /// `by` is the name of the system's class that was used, for the log.
  case words([SpokenWord], by: String? = nil)
  /// `cause` is technical and safe to log (`SpeechFailed`).
  case failure(SpeechWindowFailure, cause: String? = nil, by: String? = nil)
  case cancelled

  /// The answer of the channel. Times are whole milliseconds after the window's start.
  private var answer: [String: Any] {
    switch self {
    case .cancelled: return ["cancelled": true]
    case .failure(let failure, let cause, let by):
      var map: [String: Any] = ["failure": failure.rawValue]
      map["cause"] = cause
      map["system"] = by
      return map
    case .words(let words, let by):
      var answer: [String: Any] = [
        "words": words.map { word -> [String: Any] in
          var map: [String: Any] = ["text": word.text]
          map["startMs"] = Self.ms(word.start)
          map["endMs"] = Self.ms(word.end)
          map["confidence"] = word.confidence
          return map
        }
      ]
      answer["system"] = by
      return answer
    }
  }

  /// `answer` with what is known about the audio and the time it took.
  func wire(_ facts: SpeechFacts = SpeechFacts()) -> [String: Any] {
    var map = answer
    map["audio"] = facts.audio?.wire
    if facts.times != SpeechTimes() { map["times"] = facts.times.wire }
    return map
  }

  private static func ms(_ seconds: Double?) -> Int? {
    guard let seconds = seconds, seconds.isFinite else { return nil }
    return Int((seconds * 1000).rounded())
  }
}

/// How long the steps of a request took, in milliseconds; nil for one that did not run.
struct SpeechTimes: Equatable {
  /// Waiting for an earlier request that was cancelled for this one, or just before it.
  var wait: Int?
  var cut: Int?
  /// The rest of the recognition: getting it ready, the words, and its end.
  var recognise: Int?

  static func ms(since began: Date) -> Int { max(0, Int(Date().timeIntervalSince(began) * 1000)) }

  var wire: [String: Int] {
    var map: [String: Int] = [:]
    map["wait"] = wait
    map["cut"] = cut
    map["recognise"] = recognise
    return map
  }
}

/// What is known about a request beside its outcome.
struct SpeechFacts: Equatable {
  var audio: AudioFacts?
  var times = SpeechTimes()
}

/// Runs one request at a time: finds the file, cuts the window and has it recognised. Everything
/// starts and is cancelled on the main thread, in the order Dart asked; the work itself is not done
/// there. Neither the audio nor the words outlive the answer, and nothing here logs.
@MainActor
final class WindowListener {
  private let engines: SpeechEngines
  private let files: LinkedFileAccess
  private var running: (id: Int, task: Task<(SpeechWindowOutcome, SpeechFacts), Never>)?

  init(engines: SpeechEngines, files: LinkedFileAccess) {
    self.engines = engines
    self.files = files
  }

  /// Answers exactly once. A request that still runs is cancelled, and this one begins when that
  /// has ended, so two never run together.
  func recognise(
    _ window: SpeechWindow, _ answer: @escaping (SpeechWindowOutcome, SpeechFacts) -> Void
  ) {
    let previous = running?.task
    previous?.cancel()
    let task = Task.detached(priority: .utility) { [engines, files] in
      var facts = SpeechFacts()
      if let previous = previous {
        let began = Date()
        _ = await previous.value
        facts.times.wait = SpeechTimes.ms(since: began)
      }
      let outcome = await Self.run(window, engines, files, &facts)
      return (outcome, facts)
    }
    running = (window.id, task)
    Task {
      let (outcome, facts) = await task.value
      if running?.id == window.id { running = nil }
      // A result that came although nobody wants it any more is not given.
      answer(task.isCancelled ? .cancelled : outcome, facts)
    }
  }

  func cancel(_ id: Int) {
    if running?.id == id { running?.task.cancel() }
  }

  nonisolated private static func run(
    _ window: SpeechWindow, _ engines: SpeechEngines, _ files: LinkedFileAccess,
    _ facts: inout SpeechFacts
  ) async -> SpeechWindowOutcome {
    var system: String?
    var audio: AudioFacts?
    var cut: Int?
    var began: Date?
    defer {
      facts.audio = audio
      facts.times.cut = cut
      if let began = began { facts.times.recognise = SpeechTimes.ms(since: began) - (cut ?? 0) }
    }
    do {
      try Task.checkCancellation()
      guard try await files.isClockTrusted(window.location) else {
        return .failure(.clockUncertain)
      }
      began = Date()
      let words = try await engines.recognise(
        window.language, avoiding: window.avoiding, using: { system = $0 }
      ) { format in
        let start = Date()
        defer { cut = SpeechTimes.ms(since: start) }
        return try await files.withFile(window.location) { file in
          var known = AudioFacts()
          defer { audio = known }
          return try await SpeechWindowCutter.cut(
            file, from: window.start, to: window.end, as: format, facts: &known)
        }
      }
      return .words(words, by: system)
    } catch {
      if Task.isCancelled { return .cancelled }
      if let failure = error as? SpeechWindowFailure { return .failure(failure, by: system) }
      let failed = error as? SpeechFailed ?? SpeechFailed(error)
      return .failure(failed.reason, cause: failed.cause, by: system)
    }
  }
}

/// Finds an audio file and, for a linked one, keeps the access to it just as long as it is read.
/// The same way as the player (`LinkedDocuments.hold`), so a file that is only in the cloud is
/// refused and never downloaded.
actor LinkedFileAccess {
  private let documents: LinkedDocuments
  private var trusted: [String: Bool] = [:]

  init(_ documents: LinkedDocuments) { self.documents = documents }

  /// Files whose access was not given back yet; for the checks.
  var heldCount: Int { documents.heldCount }

  /// Whether the player's time in this file can be trusted; looked up once for each file.
  func isClockTrusted(_ location: String) async throws -> Bool {
    if let known = trusted[location] { return known }
    let answer = try await withFile(location) { PlayerClock.isTrusted($0) }
    trusted[location] = answer
    return answer
  }

  func withFile<T>(_ location: String, _ body: (URL) async throws -> T) async throws -> T {
    guard location.hasPrefix(BookmarkAddress.scheme) else {
      guard FileManager.default.fileExists(atPath: location) else {
        throw SpeechWindowFailure.audioNotOnDevice
      }
      return try await body(URL(fileURLWithPath: location))
    }
    let held = documents.hold([location])
    defer { documents.close(held.handle) }
    guard case .success(let path)? = held.files.first else {
      throw SpeechWindowFailure.audioNotOnDevice
    }
    return try await body(URL(fileURLWithPath: path))
  }
}

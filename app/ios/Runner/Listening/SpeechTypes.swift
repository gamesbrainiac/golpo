import AVFoundation

/// What the device can do for one language, now. The raw values are the answers of the channel
/// (`SpeechSupport` in golpo_core, which explains them).
enum SpeechSupport: String {
  case ready, needsDownload, needsPermission, permissionRefused, languageUnsupported
  case deviceUnsupported
}

/// Why nothing was recognised (`SpeechWindowFailure` in golpo_core). It carries no text on purpose:
/// a system error can hold a path or words.
enum SpeechWindowFailure: String, Error {
  case notReady, audioNotOnDevice, audioUnreadable, clockUncertain, failed
}

/// `SpeechWindowFailure.failed` or `audioUnreadable` with a short technical cause, so that a failure
/// on somebody's iPhone can be explained. The cause goes into the app's log and its list of last
/// attempts: it is a fixed word of ours, with the code of a system call where there is one, or the
/// domain and code of a system error and of the errors under it, and never a text the system wrote.
struct SpeechFailed: Error, Equatable {
  let cause: String
  let reason: SpeechWindowFailure

  /// Only a word that stands in this source.
  init(_ word: StaticString, _ code: OSStatus? = nil, reason: SpeechWindowFailure = .failed) {
    self.init(cause: code.map { "\(word) \($0)" } ?? "\(word)", reason)
  }

  init(_ error: Error, reason: SpeechWindowFailure = .failed) {
    let error = error as NSError
    self.init(
      cause: ([error] + error.underlyingErrors.prefix(2).map { $0 as NSError })
        .map { "\(Self.name($0.domain)) \($0.code)" }.joined(separator: " < "), reason)
  }

  private init(cause: String, _ reason: SpeechWindowFailure) {
    self.cause = cause
    self.reason = reason
  }

  /// Says in which step it happened, such as `download NSURLErrorDomain -1009`.
  func during(_ step: StaticString) -> SpeechFailed { SpeechFailed(cause: "\(step) \(cause)", reason) }

  func and(_ other: SpeechFailed) -> SpeechFailed {
    SpeechFailed(cause: "\(cause); \(other.cause)", reason)
  }

  /// A domain is a name. Whatever looks like more than one is left out.
  private static func name(_ domain: String) -> String {
    let allowed = domain.utf8.allSatisfy {
      (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        || [45, 46, 95].contains($0)  // - . _
    }
    return allowed && !domain.isEmpty && domain.utf8.count <= 80 ? domain : "other-domain"
  }
}

/// One word, with its times in seconds after the start of the audio it was heard in. Never logged.
struct SpokenWord: Equatable {
  let text: String
  let start: Double?
  let end: Double?
  let confidence: Double?
}

/// Gives the audio in the format an engine wants.
typealias SpeechAudio = (AVAudioFormat) async throws -> AVAudioPCMBuffer

/// One way of the system to turn speech into words on the device (locate-by-listening design D1).
protocol SpeechEngine {
  /// The name of Apple's class behind it, for the log.
  var name: String { get }

  /// Asks the listener nothing and loads nothing.
  func support(_ language: String) async -> SpeechSupport

  /// Makes `language` ready as far as possible: the only place that lets the system ask for a
  /// permission or load language data. What came of it is what `support` says next; the answer is
  /// what went wrong on the way, for the log.
  func prepare(_ language: String, languagesInUse: Set<String>) async -> SpeechFailed?

  /// The system calls `language` installed and has no model for it. Another engine that is ready is
  /// then better than this one.
  func isStuck(_ language: String) async -> Bool

  /// What the system says about `language`, as names and numbers, to explain a failure. Changes
  /// nothing.
  func facts(_ language: String) async -> [String: String]

  /// Called only while `support` says `ready`. Ends soon after its task is cancelled.
  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord]
}

extension SpeechEngine {
  func isStuck(_ language: String) async -> Bool { false }
  func facts(_ language: String) async -> [String: String] { ["system": name] }
}

/// Which engine is used: the first that knows the language.
struct SpeechEngines {
  let inOrder: [SpeechEngine]

  /// iOS 26 and later: the new transcriber, then the one for older iPhones. Before: the old
  /// recogniser. Nothing else is tried.
  static func ofThisSystem() -> SpeechEngines {
    if #available(iOS 26.0, macOS 26.0, *) {
      return SpeechEngines(inOrder: [
        AnalyzerEngine(system: SpeechTranscriberSystem()),
        AnalyzerEngine(system: DictationTranscriberSystem()),
      ])
    }
    return SpeechEngines(inOrder: [LegacySpeechEngine(system: AppleLegacySpeech())])
  }

  /// The engine for `language` and what it can do now. Without one the answer says whether another
  /// language would work.
  func choose(_ language: String) async -> (engine: SpeechEngine?, support: SpeechSupport) {
    var without = SpeechSupport.deviceUnsupported
    var stuck: (SpeechEngine, SpeechSupport)?
    for engine in inOrder {
      switch await engine.support(language) {
      case .deviceUnsupported: continue
      case .languageUnsupported: without = .languageUnsupported
      case .ready: return (engine, .ready)
      case let support:
        if stuck != nil { continue }
        guard await engine.isStuck(language) else { return (engine, support) }
        stuck = (engine, support)
      }
    }
    return stuck ?? (nil, without)
  }

  /// `failed` is what went wrong on the way, `system` the engine that was prepared last.
  func prepare(_ language: String, languagesInUse: Set<String>) async
    -> (support: SpeechSupport, failed: SpeechFailed?, system: String?)
  {
    var failed: SpeechFailed?
    var last: String?
    // When an engine turns out to be of no use, the next one has its turn at once: the listener has
    // agreed already.
    for _ in inOrder {
      let (engine, support) = await choose(language)
      guard let engine = engine, support == .needsDownload || support == .needsPermission,
        engine.name != last
      else { break }
      last = engine.name
      failed = await engine.prepare(language, languagesInUse: languagesInUse)
    }
    return (await choose(language).support, failed, last)
  }

  func facts(_ language: String) async -> [[String: String]] {
    var facts: [[String: String]] = []
    for engine in inOrder { facts.append(await engine.facts(language)) }
    return facts
  }

  /// `using` is told the engine's name before it starts. The engine called `avoiding` has just
  /// failed: another one that is ready is used instead, and it again only when there is none.
  func recognise(
    _ language: String, avoiding: String? = nil, using: (String) -> Void = { _ in },
    _ audio: SpeechAudio
  ) async throws -> [SpokenWord] {
    var (engine, support) = await choose(language)
    if let avoiding = avoiding {
      for other in inOrder where other.name != avoiding {
        if await other.support(language) == .ready {
          (engine, support) = (other, .ready)
          break
        }
      }
    }
    guard let engine = engine, support == .ready else { throw SpeechWindowFailure.notReady }
    try Task.checkCancellation()
    using(engine.name)
    return try await engine.recognise(language, audio)
  }
}

/// A language name such as `en`, `en-GB` or `zh_Hans_CN`, with what is usual filled in.
struct SpokenLanguage {
  private let full: Locale.Language
  let hasRegion: Bool

  init(_ name: String) {
    let language = Locale.Language(identifier: name)
    hasRegion = language.region != nil
    // "und" is a book's way to say "unknown"; the system would fill in English.
    full = Locale.Language(
      identifier: language.languageCode == "und" ? "" : language.maximalIdentifier)
  }

  /// `en-US` for `en`; the name itself, in one spelling, when it has a region.
  var withRegion: String {
    [full.languageCode?.identifier, full.region?.identifier].compactMap { $0 }.joined(
      separator: "-")
  }

  /// The same language in the same script, wherever it is spoken.
  func isSame(as other: String) -> Bool {
    let other = SpokenLanguage(other).full
    return full.languageCode == other.languageCode && full.script == other.script
  }
}

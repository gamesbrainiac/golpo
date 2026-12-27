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
  /// Asks the listener nothing and loads nothing.
  func support(_ language: String) async -> SpeechSupport

  /// Makes `language` ready as far as possible: the only place that lets the system ask for a
  /// permission or load language data. What came of it is what `support` says next.
  func prepare(_ language: String, languagesInUse: Set<String>) async

  /// Called only while `support` says `ready`. Ends soon after its task is cancelled.
  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord]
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
    for engine in inOrder {
      switch await engine.support(language) {
      case .deviceUnsupported: continue
      case .languageUnsupported: without = .languageUnsupported
      case let support: return (engine, support)
      }
    }
    return (nil, without)
  }

  func prepare(_ language: String, languagesInUse: Set<String>) async -> SpeechSupport {
    let (engine, support) = await choose(language)
    guard let engine = engine, support != .ready, support != .permissionRefused else {
      return support
    }
    await engine.prepare(language, languagesInUse: languagesInUse)
    return await choose(language).support
  }

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    let (engine, support) = await choose(language)
    guard let engine = engine, support == .ready else { throw SpeechWindowFailure.notReady }
    try Task.checkCancellation()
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

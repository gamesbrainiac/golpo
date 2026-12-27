import AVFoundation
import Speech

/// What `AnalyzerEngine` needs from one of the two transcribers of iOS 26; the checks in
/// `RunnerTests/Listening` replace it. Languages are names such as `en-GB`.
protocol AnalyzerSystem {
  var name: String { get }
  var isAvailable: Bool { get }
  /// The system's own choice of a region for `language`, or nil.
  func supported(_ language: String) async -> String?
  func installed() async -> [String]

  /// The languages this app has reserved, and how many it may.
  func reserved() async -> [String]
  var reservedLimit: Int { get }
  func reserve(_ language: String) async throws
  func release(_ language: String) async

  /// Loads the data from Apple through the system.
  func download(_ language: String) async throws

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord]
}

/// iOS 26 and later: `SpeechAnalyzer` with one of its transcribers (design D1). Neither needs a
/// permission.
struct AnalyzerEngine: SpeechEngine {
  let system: AnalyzerSystem
  var name: String { system.name }

  func support(_ language: String) async -> SpeechSupport {
    guard system.isAvailable else { return .deviceUnsupported }
    guard let name = await name(language) else { return .languageUnsupported }
    // Not `AssetInventory.status`: it says "supported" for a language that is installed but not
    // reserved by this app, and Golpo would ask about a download that is not needed.
    return await system.installed().contains(name) ? .ready : .needsDownload
  }

  func prepare(_ language: String, languagesInUse: Set<String>) async {
    guard let name = await name(language) else { return }
    let reserved = await system.reserved()
    if let old = Self.toRelease(
      reserved: reserved, wanted: name, inUse: languagesInUse, limit: system.reservedLimit)
    {
      await system.release(old)
    }
    // A failure shows in `support`: the data is still missing.
    if !reserved.contains(name) { try? await system.reserve(name) }
    try? await system.download(name)
  }

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    guard let name = await name(language) else { throw SpeechWindowFailure.notReady }
    // Tells the system that the data is used. At the limit it works without, as long as the data
    // is there; nothing is given up for it here, only in `prepare`.
    let reserved = await system.reserved()
    if !reserved.contains(name), reserved.count < system.reservedLimit {
      try? await system.reserve(name)
    }
    try Task.checkCancellation()
    return try await system.recognise(name, audio)
  }

  /// The system's name for `language`. For one without a region, such as `en`, the system's own
  /// choice differs from call to call: its usual region is taken (`en-US`), or another one that is
  /// installed, so that nothing is asked or loaded without need.
  private func name(_ language: String) async -> String? {
    guard let choice = await system.supported(SpokenLanguage(language).withRegion) else {
      return nil
    }
    if SpokenLanguage(language).hasRegion { return choice }
    let installed = await system.installed()
    if installed.contains(choice) { return choice }
    return installed.sorted().first { SpokenLanguage($0).isSame(as: choice) } ?? choice
  }

  /// The language to give back before `wanted` can be reserved: one that no linked text uses, or
  /// nil when there is room or every one is in use.
  static func toRelease(reserved: [String], wanted: String, inUse: Set<String>, limit: Int)
    -> String?
  {
    guard !reserved.contains(wanted), reserved.count >= limit else { return nil }
    return reserved.first { old in !inUse.contains { SpokenLanguage($0).isSame(as: old) } }
  }
}

/// The parts both transcribers share.
@available(iOS 26.0, macOS 26.0, *)
private enum Analyzer {
  static func name(_ locale: Locale) -> String { locale.identifier(.bcp47) }

  static func reserved() async -> [String] { await AssetInventory.reservedLocales.map(name) }

  static func release(_ language: String) async {
    for locale in await AssetInventory.reservedLocales where name(locale) == language {
      await AssetInventory.release(reservedLocale: locale)
    }
  }

  static func download(_ module: any SpeechModule) async throws {
    // Nil when there is nothing to load.
    try await AssetInventory.assetInstallationRequest(supporting: [module])?.downloadAndInstall()
  }

  /// Runs `module` over the audio, at low priority and without keeping the model afterwards
  /// (design D5). `results` collects the texts until the analyzer has finished.
  static func run(
    _ module: any SpeechModule, _ audio: SpeechAudio,
    results: @escaping @Sendable () async throws -> [AttributedString]
  ) async throws -> [SpokenWord] {
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
    else { throw SpeechFailed("no-audio-format") }
    let buffer = try await audio(format)
    let analyzer = SpeechAnalyzer(
      modules: [module], options: .init(priority: .utility, modelRetention: .whileInUse))
    return try await withTaskCancellationHandler {
      async let texts = results()
      let input = AsyncStream<AnalyzerInput> {
        $0.yield(AnalyzerInput(buffer: buffer))
        $0.finish()
      }
      do {
        if let last = try await analyzer.analyzeSequence(input) {
          try await analyzer.finalizeAndFinish(through: last)
        } else {
          await analyzer.cancelAndFinishNow()
        }
      } catch let error as CancellationError {
        // Apple: when the session fails, a waiting call throws "the same error (or a
        // CancellationError)". Unless we cancelled, the results hold the real one.
        if !Task.isCancelled { _ = try await texts }
        throw error
      }
      return try await texts.flatMap(words)
    } onCancel: {
      Task { await analyzer.cancelAndFinishNow() }
    }
  }

  private static func words(_ text: AttributedString) -> [SpokenWord] {
    text.runs.compactMap { run in
      let word = String(text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
      if word.isEmpty { return nil }
      return SpokenWord(
        text: word, start: run.audioTimeRange?.start.seconds, end: run.audioTimeRange?.end.seconds,
        confidence: run.transcriptionConfidence)
    }
  }
}

/// `SpeechTranscriber`: the newest models, not on every iPhone with iOS 26.
@available(iOS 26.0, macOS 26.0, *)
struct SpeechTranscriberSystem: AnalyzerSystem {
  let name = "SpeechTranscriber"
  var isAvailable: Bool { SpeechTranscriber.isAvailable }
  var reservedLimit: Int { AssetInventory.maximumReservedLocales }

  private func module(_ language: String) -> SpeechTranscriber {
    SpeechTranscriber(
      locale: Locale(identifier: language), transcriptionOptions: [], reportingOptions: [],
      attributeOptions: [.audioTimeRange, .transcriptionConfidence])
  }

  func supported(_ language: String) async -> String? {
    await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
      .map(Analyzer.name)
  }
  func installed() async -> [String] {
    await SpeechTranscriber.installedLocales.map(Analyzer.name)
  }
  func reserved() async -> [String] { await Analyzer.reserved() }
  func reserve(_ language: String) async throws {
    try await AssetInventory.reserve(locale: Locale(identifier: language))
  }
  func release(_ language: String) async { await Analyzer.release(language) }
  func download(_ language: String) async throws { try await Analyzer.download(module(language)) }

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    let module = module(language)
    return try await Analyzer.run(module, audio) {
      try await module.results.reduce(into: []) { $0.append($1.text) }
    }
  }
}

/// `DictationTranscriber`: the older models, on every device with iOS 26.
@available(iOS 26.0, macOS 26.0, *)
struct DictationTranscriberSystem: AnalyzerSystem {
  let name = "DictationTranscriber"
  var isAvailable: Bool { true }
  var reservedLimit: Int { AssetInventory.maximumReservedLocales }

  private func module(_ language: String) -> DictationTranscriber {
    DictationTranscriber(
      locale: Locale(identifier: language), contentHints: [], transcriptionOptions: [],
      reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
  }

  func supported(_ language: String) async -> String? {
    await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
      .map(Analyzer.name)
  }
  func installed() async -> [String] {
    await DictationTranscriber.installedLocales.map(Analyzer.name)
  }
  func reserved() async -> [String] { await Analyzer.reserved() }
  func reserve(_ language: String) async throws {
    try await AssetInventory.reserve(locale: Locale(identifier: language))
  }
  func release(_ language: String) async { await Analyzer.release(language) }
  func download(_ language: String) async throws { try await Analyzer.download(module(language)) }

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    let module = module(language)
    return try await Analyzer.run(module, audio) {
      try await module.results.reduce(into: []) { $0.append($1.text) }
    }
  }
}

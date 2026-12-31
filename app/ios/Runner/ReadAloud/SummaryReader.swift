import AVFoundation

/// How a reading ended; Dart knows the names.
enum ReadingEnd: String {
  case finished, stopped, noVoice, failed
}

/// Which voice reads a text.
enum VoiceChoice {
  /// The languages of `offered` (BCP 47, as the voices name them) that can read `wanted`, the best
  /// first: the same region, then the region of a language in `preferred`, then the others.
  static func languages(for wanted: String, preferred: [String], offered: [String]) -> [String] {
    guard let spoken = language(of: wanted) else { return [] }
    var seen = Set<String>()
    let fitting = offered.filter { language(of: $0) == spoken && seen.insert($0).inserted }
    let regions = ([wanted] + preferred.filter { language(of: $0) == spoken }).compactMap(region(of:))
    func rank(_ tag: String) -> Int {
      region(of: tag).flatMap(regions.firstIndex(of:)) ?? regions.count
    }
    return fitting.enumerated()
      .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
      .map(\.element)
  }

  private static func language(of tag: String) -> String? {
    guard let code = Locale.Language(identifier: tag).languageCode?.identifier, code != "und" else {
      return nil
    }
    return code
  }

  private static func region(of tag: String) -> String? {
    Locale.Language(identifier: tag).region?.identifier
  }

  /// The voice that the user chose for the language, or the one of the system. All of them are on
  /// the device; nil when there is none.
  static func voice(for wanted: String) -> AVSpeechSynthesisVoice? {
    let offered = AVSpeechSynthesisVoice.speechVoices().map(\.language)
    return languages(for: wanted, preferred: Locale.preferredLanguages, offered: offered)
      .lazy.compactMap { AVSpeechSynthesisVoice(language: $0) }.first
  }
}

/// Reads one text aloud (add-book-summaries design D10), in the audio session of the app: Dart
/// pauses the book and activates the session first, and hears of a call or lost headphones as for
/// the book. It goes on while the screen is locked, like the book. A summary is private: never log
/// a piece of it. Used on the main thread only.
final class SummaryReader: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
  /// How often it looks whether the synthesizer still speaks; without a word at two looks in a row
  /// the reading has failed.
  static let watch: TimeInterval = 3

  private let synthesizer: AVSpeechSynthesizer
  private var last: AVSpeechUtterance?
  private var done: ((ReadingEnd) -> Void)?
  private var timer: Timer?
  private var misses = 0

  /// `done` gets the end once, on the main thread.
  init(synthesizer: AVSpeechSynthesizer = AVSpeechSynthesizer(), done: @escaping (ReadingEnd) -> Void) {
    self.synthesizer = synthesizer
    self.done = done
    super.init()
    synthesizer.delegate = self
  }

  func read(_ pieces: [String], voice: AVSpeechSynthesisVoice?) {
    guard let voice = voice else { return end(.noVoice) }
    let utterances = pieces.map { piece -> AVSpeechUtterance in
      let utterance = AVSpeechUtterance(string: piece)
      utterance.voice = voice
      utterance.postUtteranceDelay = 0.3
      return utterance
    }
    guard let last = utterances.last else { return end(.finished) }
    self.last = last
    utterances.forEach(synthesizer.speak)
    timer = Timer.scheduledTimer(withTimeInterval: Self.watch, repeats: true) { [weak self] _ in
      self?.look()
    }
  }

  /// Harmless when it is over.
  func stop() {
    end(.stopped)
  }

  func look() {
    misses = synthesizer.isSpeaking ? 0 : misses + 1
    if misses >= 2 { end(.failed) }
  }

  private func end(_ how: ReadingEnd) {
    guard let done = done else { return }
    self.done = nil
    timer?.invalidate()
    synthesizer.delegate = nil
    synthesizer.stopSpeaking(at: .immediate)
    done(how)
  }

  func speechSynthesizer(_: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    DispatchQueue.main.async { if utterance === self.last { self.end(.finished) } }
  }

  func speechSynthesizer(_: AVSpeechSynthesizer, didCancel _: AVSpeechUtterance) {
    DispatchQueue.main.async { self.end(.stopped) }
  }
}

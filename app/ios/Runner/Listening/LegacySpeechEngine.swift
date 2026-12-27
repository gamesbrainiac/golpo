import AVFoundation
import Speech

/// What `LegacySpeechEngine` needs from `SFSpeechRecognizer`; the checks in `RunnerTests/Listening`
/// replace it.
protocol LegacySpeechSystem {
  var permission: SFSpeechRecognizerAuthorizationStatus { get }
  func askPermission() async

  /// The names of all languages, also those that only a server can recognise.
  var languages: [String] { get }

  /// Whether this device recognises `language` without a server.
  func isOnDevice(_ language: String) -> Bool

  /// Starts `request` and calls back until a final result or an error. Returns how to cancel it.
  func start(
    _ language: String, _ request: SFSpeechRecognitionRequest,
    _ callback: @escaping ([SpokenWord]?, Bool, Error?) -> Void) -> (() -> Void)?
}

/// iOS 16.1 to 18: `SFSpeechRecognizer`, only where it works on the device (design D1). Apple: a
/// request honours `requiresOnDeviceRecognition` "only if the supportsOnDeviceRecognition property
/// is also true", so that is asked right before every request.
struct LegacySpeechEngine: SpeechEngine {
  let system: LegacySpeechSystem
  let name = "SFSpeechRecognizer"

  func support(_ language: String) async -> SpeechSupport {
    // First what the device can do: nobody is asked for a permission that would lead nowhere.
    guard let name = name(language) else {
      return system.isOnDevice("en-US") ? .languageUnsupported : .deviceUnsupported
    }
    if !system.isOnDevice(name) {
      return system.isOnDevice("en-US") ? .languageUnsupported : .deviceUnsupported
    }
    switch system.permission {
    case .authorized: return .ready
    case .notDetermined: return .needsPermission
    default: return .permissionRefused
    }
  }

  /// Only the permission: there is no call that loads a language here.
  func prepare(_ language: String, languagesInUse: Set<String>) async -> SpeechFailed? {
    if await support(language) == .needsPermission { await system.askPermission() }
    return nil
  }

  func recognise(_ language: String, _ audio: SpeechAudio) async throws -> [SpokenWord] {
    guard let name = name(language) else { throw SpeechWindowFailure.notReady }
    guard
      let format = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)
    else { throw SpeechFailed("no-audio-format") }
    let buffer = try await audio(format)
    try Task.checkCancellation()

    let request = SFSpeechAudioBufferRecognitionRequest()
    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = false
    request.taskHint = .dictation
    request.append(buffer)
    request.endAudio()

    let once = OneAnswer()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        once.wait(continuation)
        // Never without the check: the request would go to a server.
        guard system.permission == .authorized, system.isOnDevice(name) else {
          once.end(.failure(SpeechWindowFailure.notReady))
          return
        }
        let cancel = system.start(name, request) { words, isFinal, error in
          if let error = error {
            once.end(Self.isSilence(error) ? .success([]) : .failure(SpeechFailed(error)))
          } else if isFinal {
            once.end(.success(words ?? []))
          }
        }
        guard let cancel = cancel else {
          once.end(.failure(SpeechFailed("no-recogniser")))
          return
        }
        once.onCancel(cancel)
      }
    } onCancel: {
      once.cancel()
    }
  }

  /// One of the system's names, never the text's own: for a language it does not know the system
  /// would silently take the keyboard's.
  private func name(_ language: String) -> String? {
    let wanted = SpokenLanguage(language)
    let same = system.languages.sorted().filter { wanted.isSame(as: $0) }
    let exact = same.filter { SpokenLanguage($0).withRegion == wanted.withRegion }
    return exact.first { system.isOnDevice($0) } ?? same.first { system.isOnDevice($0) }
      ?? exact.first ?? same.first
  }

  /// "No speech detected": an ordinary answer for music and pauses.
  private static func isSilence(_ error: Error) -> Bool {
    let error = error as NSError
    return error.domain == "kAFAssistantErrorDomain" && error.code == 1110
  }
}

/// Hands over the first answer and drops every later one; a cancel answers at once, whether or not
/// the system still calls back.
private final class OneAnswer: @unchecked Sendable {
  private let lock = NSLock()
  private var waiting: CheckedContinuation<[SpokenWord], Error>?
  private var stop: (() -> Void)?
  private var cancelled = false

  func wait(_ continuation: CheckedContinuation<[SpokenWord], Error>) {
    lock.lock()
    let late = cancelled
    if !late { waiting = continuation }
    lock.unlock()
    if late { continuation.resume(throwing: CancellationError()) }
  }

  func end(_ result: Result<[SpokenWord], Error>) {
    lock.lock()
    let continuation = waiting
    waiting = nil
    stop = nil
    lock.unlock()
    continuation?.resume(with: result)
  }

  func onCancel(_ stop: @escaping () -> Void) {
    lock.lock()
    let late = cancelled
    if waiting != nil { self.stop = stop }
    lock.unlock()
    if late { stop() }
  }

  func cancel() {
    lock.lock()
    cancelled = true
    let stop = self.stop
    lock.unlock()
    stop?()
    end(.failure(CancellationError()))
  }
}

/// `SFSpeechRecognizer` itself.
struct AppleLegacySpeech: LegacySpeechSystem {
  var permission: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }

  /// Needs `NSSpeechRecognitionUsageDescription`: without it the system ends the app.
  func askPermission() async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      SFSpeechRecognizer.requestAuthorization { _ in done.resume() }
    }
  }

  var languages: [String] {
    SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) }
  }

  func isOnDevice(_ language: String) -> Bool {
    recogniser(language)?.supportsOnDeviceRecognition ?? false
  }

  func start(
    _ language: String, _ request: SFSpeechRecognitionRequest,
    _ callback: @escaping ([SpokenWord]?, Bool, Error?) -> Void
  ) -> (() -> Void)? {
    guard let recogniser = recogniser(language), recogniser.isAvailable,
      recogniser.supportsOnDeviceRecognition
    else { return nil }
    // Away from the main thread, which belongs to playback and scrolling.
    recogniser.queue = OperationQueue()
    let task = recogniser.recognitionTask(with: request) { result, error in
      // Kept until the answer: the task does not hold its recogniser.
      withExtendedLifetime(recogniser) {
        callback(result?.bestTranscription.segments.map(Self.word), result?.isFinal ?? false, error)
      }
    }
    return { task.cancel() }
  }

  private func recogniser(_ language: String) -> SFSpeechRecognizer? {
    SFSpeechRecognizer(locale: Locale(identifier: language))
  }

  /// A confidence of 0 means that the system gave none.
  private static func word(_ segment: SFTranscriptionSegment) -> SpokenWord {
    SpokenWord(
      text: segment.substring, start: segment.timestamp,
      end: segment.timestamp + segment.duration,
      confidence: segment.confidence > 0 ? Double(segment.confidence) : nil)
  }
}

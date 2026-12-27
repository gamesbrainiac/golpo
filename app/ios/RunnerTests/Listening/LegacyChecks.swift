import AVFoundation
import Speech

/// The recogniser of iOS 16 to 18, as a stand-in that keeps every request it is given.
final class StandInLegacy: LegacySpeechSystem {
  var permission = SFSpeechRecognizerAuthorizationStatus.authorized
  var answer = SFSpeechRecognizerAuthorizationStatus.authorized
  var languages = ["en-US", "en-GB", "nl-NL", "de-DE"]
  var onDevice: Set<String> = ["en-US", "en-GB"]
  var questions = 0
  var started: [(language: String, request: SFSpeechRecognitionRequest)] = []
  var stopped = 0
  var reply: (@escaping ([SpokenWord]?, Bool, Error?) -> Void) -> Void = { $0([], true, nil) }
  /// Runs when the audio is cut, between the first question and the request.
  var onAudio: () -> Void = {}

  func askPermission() async {
    questions += 1
    permission = answer
  }
  func isOnDevice(_ language: String) -> Bool { onDevice.contains(language) }
  func start(
    _ language: String, _ request: SFSpeechRecognitionRequest,
    _ callback: @escaping ([SpokenWord]?, Bool, Error?) -> Void
  ) -> (() -> Void)? {
    started.append((language, request))
    reply(callback)
    return { self.stopped += 1 }
  }

  var audio: SpeechAudio {
    { format in
      self.onAudio()
      let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
      audio.frameLength = 1600
      return audio
    }
  }
}

func cause(_ body: () async throws -> [SpokenWord]) async -> String? {
  do {
    _ = try await body()
    return nil
  } catch { return (error as? SpeechFailed)?.cause }
}

func checkLegacy() async {
  let system = StandInLegacy()
  let engine = LegacySpeechEngine(system: system)
  let engines = SpeechEngines(inOrder: [engine])
  let word = SpokenWord(text: "a", start: 0, end: 1, confidence: nil)

  // Permission: only `prepare` asks, once, and only where it leads somewhere.
  system.permission = .notDetermined
  expect(await engine.support("en"), .needsPermission, "the permission is still open")
  expect(
    await failure { try await engines.recognise("en", system.audio) }, .notReady,
    "a recognition does not ask for it")
  expect(await engines.prepare("nl", languagesInUse: []).support, .languageUnsupported, "Dutch by server")
  expect(system.questions, 0, "nobody was asked yet")
  expect(await engines.prepare("en", languagesInUse: []).support, .ready, "prepare asks")
  expect(await engines.prepare("en", languagesInUse: []).support, .ready, "and has it then")
  expect(system.questions, 1, "asked once")
  for refused in [SFSpeechRecognizerAuthorizationStatus.denied, .restricted] {
    system.permission = refused
    expect(await engine.support("en"), .permissionRefused, "refused")
    expect(await engines.prepare("en", languagesInUse: []).support, .permissionRefused, "stays refused")
  }
  expect(system.questions, 1, "a refusal is not asked again")
  system.permission = .authorized
  expect(system.started.count, 0, "no request so far")

  // Only on the device.
  expect(await engine.support("nl"), .languageUnsupported, "a language that needs a server")
  expect(await engine.support("la"), .languageUnsupported, "a language nobody knows")
  system.onDevice = []
  expect(await engine.support("en"), .deviceUnsupported, "a device that needs a server")
  for language in ["en", "nl", "la"] {
    expect(
      await failure { try await engines.recognise(language, system.audio) }, .notReady,
      "no recognition of \(language) by a server")
    expect(
      await failure { try await engine.recognise(language, system.audio) }, .notReady,
      "nor when the engine is asked directly")
  }
  system.onDevice = ["en-US"]
  system.onAudio = { system.onDevice = [] }
  expect(
    await failure { try await engines.recognise("en", system.audio) }, .notReady,
    "the device lost the language while the audio was cut")
  expect(system.started.count, 0, "none of them made a request")
  system.onAudio = {}

  system.onDevice = ["en-US", "en-GB"]
  system.reply = { $0([word], true, nil) }
  let words = try? await engines.recognise("en-GB", system.audio)
  expect(words, [word], "a recognition on the device")
  _ = try? await engines.recognise("en", system.audio)
  _ = try? await engines.recognise("en-AU", system.audio)
  expect(
    system.started.map { $0.language }, ["en-GB", "en-US", "en-GB"], "the nearest language there")
  expect(
    system.started.allSatisfy { $0.request.requiresOnDeviceRecognition }, true,
    "every request stays on the device")
  expect(
    system.started.contains { $0.request.shouldReportPartialResults }, false, "no partial results")

  // Ends.
  system.reply = {
    $0(nil, false, NSError(domain: "kAFAssistantErrorDomain", code: 1110))
    $0([word], true, nil)
  }
  expect(try? await engine.recognise("en", system.audio), [], "silence, and a second answer")
  system.reply = { $0(nil, false, NSError(domain: "kAFAssistantErrorDomain", code: 203)) }
  expect(
    await cause { try await engine.recognise("en", system.audio) }, "kAFAssistantErrorDomain 203",
    "an error")

  var callback: (([SpokenWord]?, Bool, Error?) -> Void)?
  system.reply = { callback = $0 }
  system.stopped = 0
  let task = Task { try await engine.recognise("en", system.audio) }
  while callback == nil { await Task.yield() }
  let began = Date()
  task.cancel()
  let result = await task.result
  expect((try? result.get()) == nil, true, "a cancelled request has no words")
  expect(Date().timeIntervalSince(began) < 0.5, true, "and ends without waiting for the system")
  expect(system.stopped, 1, "the system's task is cancelled")
  callback?([word], true, nil)  // Would crash if it were given twice.
}

import AVFoundation

// Reading a summary aloud (add-book-summaries 4.1) without a device: `run.sh` next to this file.
// The synthesizer is a stand-in, so nothing is heard. Exit status 0 when every check passes.

var failures: [String] = []
var checks = 0

func expect<T: Equatable>(_ got: T, _ want: T, _ what: String) {
  checks += 1
  if got != want { failures.append("\(what): wanted \(want), got \(got)") }
}

func turn() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

final class SilentSynthesizer: AVSpeechSynthesizer {
  var spoken: [AVSpeechUtterance] = []
  var stops = 0
  var speaks = true
  override var isSpeaking: Bool { speaks }
  override func speak(_ utterance: AVSpeechUtterance) { spoken.append(utterance) }
  override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
    stops += 1
    return true
  }
}

func reading(_ pieces: [String], voice: AVSpeechSynthesisVoice?) -> (
  SummaryReader, SilentSynthesizer, () -> [ReadingEnd]
) {
  let synthesizer = SilentSynthesizer()
  var ends: [ReadingEnd] = []
  let reader = SummaryReader(synthesizer: synthesizer) { ends.append($0) }
  reader.read(pieces, voice: voice)
  return (reader, synthesizer, { ends })
}

let offered = ["de-DE", "en-AU", "en-GB", "en-US", "en-US", "pt-BR", "pt-PT", "zh-CN"]
func languages(_ wanted: String, _ preferred: [String] = ["de-DE"]) -> [String] {
  VoiceChoice.languages(for: wanted, preferred: preferred, offered: offered)
}
expect(languages("en-US"), ["en-US", "en-AU", "en-GB"], "the region of the text")
expect(languages("en", ["de-DE", "en-GB"]), ["en-GB", "en-AU", "en-US"], "the region of the user")
expect(languages("en-US", ["en-GB"]), ["en-US", "en-GB", "en-AU"], "the text before the user")
expect(languages("en"), ["en-AU", "en-GB", "en-US"], "no region")
expect(languages("eng"), ["en-AU", "en-GB", "en-US"], "three letters")
expect(languages("fr"), [], "no voice")
expect(languages(""), [], "no language")
expect(languages("und"), [], "unknown language")

let voice = AVSpeechSynthesisVoice.speechVoices().first
if voice == nil { print("read aloud: this Mac has no voice, so only the choice was checked") }
if let voice = voice {
  do {
    let (reader, synthesizer, ends) = reading(["One.", "Two."], voice: voice)
    expect(synthesizer.spoken.map(\.speechString), ["One.", "Two."], "the pieces")
    expect(synthesizer.spoken.allSatisfy { $0.voice == voice }, true, "the voice")
    reader.speechSynthesizer(synthesizer, didFinish: synthesizer.spoken[0])
    turn()
    expect(ends(), [], "after the first piece")
    reader.speechSynthesizer(synthesizer, didFinish: synthesizer.spoken[1])
    turn()
    expect(ends(), [.finished], "after the last piece")
    reader.stop()
    expect(ends(), [.finished], "only one end")
  }
  do {
    let (reader, synthesizer, ends) = reading(["One."], voice: voice)
    reader.stop()
    expect(synthesizer.stops, 1, "silent")
    reader.speechSynthesizer(synthesizer, didCancel: synthesizer.spoken[0])
    turn()
    expect(ends(), [.stopped], "stopped once")
  }
  do {
    let (reader, synthesizer, ends) = reading(["One."], voice: voice)
    synthesizer.speaks = false
    reader.look()
    synthesizer.speaks = true
    reader.look()
    synthesizer.speaks = false
    reader.look()
    expect(ends(), [], "a short silence")
    reader.look()
    expect(ends(), [.failed], "a synthesizer that says nothing")
  }
  do {
    let (_, _, ends) = reading([], voice: voice)
    expect(ends(), [.finished], "nothing to read")
  }
}
do {
  let (_, synthesizer, ends) = reading(["One."], voice: nil)
  expect(ends(), [.noVoice], "no voice")
  expect(synthesizer.spoken.count, 0, "nothing spoken without a voice")
}

if failures.isEmpty {
  print("read aloud: \(checks) checks passed")
} else {
  failures.forEach { print("FAILED \($0)") }
  exit(1)
}

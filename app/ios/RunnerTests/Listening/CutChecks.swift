import AVFoundation

func cutFailed(_ url: URL, _ start: Double, _ end: Double) async -> SpeechFailed? {
  var facts = AudioFacts()
  do {
    _ = try await SpeechWindowCutter.cut(url, from: start, to: end, as: formats[0], facts: &facts)
    return nil
  } catch { return error as? SpeechFailed }
}

func cutFailure(_ url: URL, _ start: Double, _ end: Double) async -> SpeechWindowFailure? {
  await cutFailed(url, start, end)?.reason
}

/// What the recognisers ask for: 16 kHz in whole numbers or in floats.
let formats = [AVAudioCommonFormat.pcmFormatInt16, .pcmFormatFloat32].map {
  AVAudioFormat(commonFormat: $0, sampleRate: 16000, channels: 1, interleaved: true)!
}

func floats(_ audio: AVAudioPCMBuffer) -> [Float] {
  let count = Int(audio.frameLength)
  if let data = audio.floatChannelData { return (0..<count).map { data[0][$0] } }
  return (0..<count).map { Float(audio.int16ChannelData![0][$0]) / 32768 }
}

/// The blocks that sound in the first, the middle and the last fifth of a second of a cut.
func blocksHeard(_ url: URL, _ start: Double, _ end: Double, _ format: AVAudioFormat) async
  -> [Int?]
{
  var facts = AudioFacts()
  guard
    let audio = try? await SpeechWindowCutter.cut(
      url, from: start, to: end, as: format, facts: &facts)
  else { return [] }
  let samples = floats(audio)
  let length = Int(Tones.blockLength * 16000)
  let middle = samples.count / length / 2 * length
  return [0, middle, samples.count - length].map {
    Tones.block(samples[$0..<($0 + length)], rate: 16000)
  }
}

func checkCut() async {
  let blocks = 2400  // 8 minutes 21
  let mp3 = work.appendingPathComponent("variable.mp3")
  let m4b = work.appendingPathComponent("book.m4b")
  writeMp3(mp3, blocks: blocks, .variable)
  writeTones(m4b, blocks: blocks, format: kAudioFormatMPEG4AAC)

  // The premise: opened without precise timing, as AVPlayer would by itself, this MP3 has another
  // length. A cut by that clock is not the audio the listener heard.
  let guessed = try! await AVURLAsset(url: mp3).load(.duration).seconds
  expect(abs(guessed - Double(blocks) * Tones.blockLength) > 60, true, "the MP3's rate varies")

  for (file, name) in [(mp3, "MP3 with variable rate"), (m4b, "M4B")] {
    for format in formats {
      for first in [0, 700, 1200, 2000, blocks - 72] {
        let start = Double(first) * Tones.blockLength
        expect(
          await blocksHeard(file, start, start + 72 * Tones.blockLength, format),
          [first, first + 36, first + 71], "\(name), cut at \(Int(start)) s")
      }
    }
    let end = Double(blocks) * Tones.blockLength
    var facts = AudioFacts()
    let last = try? await SpeechWindowCutter.cut(
      file, from: end - 5, to: end + 10, as: formats[0], facts: &facts)
    expect(
      last.map { abs(Double($0.frameLength) / 16000 - 5) < 0.2 }, true, "\(name), ends with the file")
    expect(await cutFailure(file, end + 20, end + 35), .audioUnreadable, "\(name), after its end")
    expect(await cutFailed(file, end + 20, end + 35)?.cause, "no-audio-here", "\(name), why")
  }

  let stereo = work.appendingPathComponent("stereo.wav")
  writeTones(stereo, blocks: 40, format: kAudioFormatLinearPCM, channels: 2)
  expect(
    await blocksHeard(stereo, 0, 40 * Tones.blockLength, formats[0]), [0, 20, 39],
    "a voice in the right channel alone is heard")

  let text = work.appendingPathComponent("no.mp3")
  try! Data("not audio".utf8).write(to: text)
  expect(await cutFailure(text, 0, 5), .audioUnreadable, "a file without audio")
  expect(await cutFailure(m4b, 5, 5), .audioUnreadable, "an empty window")
}

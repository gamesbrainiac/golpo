import AVFoundation

// Files as listeners have them and AVAudioFile alone does not read (LOC-605), made when the checks
// run.

/// Four seconds of a tone as Opus in an Ogg file, which this Mac can read but not write
/// (`ffmpeg -f lavfi -i sine=f=440:d=4 -ar 16000 -c:a libopus -b:a 6k -application voip`).
let opusTone = Data(
  base64Encoded:
    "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"
    + "msO5bAYAAACGBSJvAQ4IBkQqwJbGsxUDh/0xRg==")!

/// The same audio with its table at the start, as audiobooks have it, so that the end can be cut
/// off.
func tableFirst(_ from: URL, _ to: URL) async {
  let export = AVAssetExportSession(
    asset: AVURLAsset(url: from), presetName: AVAssetExportPresetPassthrough)!
  export.outputURL = to
  export.outputFileType = .m4a
  export.shouldOptimizeForNetworkUse = true
  await export.export()
}

/// One audio track of these parts, each kept as it is coded, the first one `delay` seconds late: a
/// book that was joined from files, and one with an edit list.
func join(_ parts: [URL], each length: Double, delay: Double = 0, to: URL) async {
  let whole = AVMutableComposition()
  let track = whole.addMutableTrack(withMediaType: .audio, preferredTrackID: 1)!
  func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48000) }
  for (i, part) in parts.enumerated() {
    let asset = AVURLAsset(url: part)
    let from = try! await asset.loadTracks(withMediaType: .audio)[0]
    withExtendedLifetime(asset) {
      try! track.insertTimeRange(
        CMTimeRange(start: .zero, duration: time(length)), of: from, at: time(Double(i) * length))
    }
  }
  if delay > 0 { track.insertEmptyTimeRange(CMTimeRange(start: .zero, duration: time(delay))) }
  let export = AVAssetExportSession(asset: whole, presetName: AVAssetExportPresetPassthrough)!
  export.outputURL = to
  export.outputFileType = .mov  // `.m4a` takes one format only
  await export.export()
}

/// An M4B joined from parts, or whose audio starts late: the player goes by the table in the file.
/// The way of reading that was used first knew only the first part, and not that a book starts late.
func checkJoinedFiles() async {
  let length = 600 * Tones.blockLength
  let mono = work.appendingPathComponent("part-mono.m4a")
  let stereo = work.appendingPathComponent("part-stereo.m4a")
  let he = work.appendingPathComponent("part-he.m4a")
  writeTones(mono, blocks: 640, format: kAudioFormatMPEG4AAC)
  writeTones(stereo, blocks: 640, format: kAudioFormatMPEG4AAC, channels: 2)
  writeTones(he, blocks: 640, format: kAudioFormatMPEG4AAC_HE, channels: 2)
  for (second, name) in [(stereo, "mono and stereo"), (he, "AAC and HE-AAC")] {
    let book = work.appendingPathComponent("joined.m4b")
    try? FileManager.default.removeItem(at: book)
    await join([mono, second], each: length, to: book)
    for part in 0..<2 {
      let start = Double(part) * length + 300 * Tones.blockLength
      expect(
        await blocksHeard(book, start, start + 72 * Tones.blockLength, formats[0]),
        [300, 336, 371], "an M4B joined from \(name), part \(part + 1)")
    }
  }

  let late = work.appendingPathComponent("late.m4b")
  let delay = 80 * Tones.blockLength
  await join([mono], each: length, delay: delay, to: late)
  let start = delay + 300 * Tones.blockLength
  expect(
    await blocksHeard(late, start, start + 72 * Tones.blockLength, formats[0]), [300, 336, 371],
    "an M4B whose audio starts late")
  expect(
    await blocksHeard(late, delay - 36 * Tones.blockLength, delay + 37 * Tones.blockLength, formats[0])
      .last, 36, "a window that begins before the audio keeps its time")
}

func checkOddFiles() async {
  let blocks = 600  // 2 minutes 5
  let middle = 300.0 * Tones.blockLength
  func isRight(_ url: URL, _ what: String, codec: String? = nil) async {
    var facts = AudioFacts()
    let audio = try? await SpeechWindowCutter.cut(
      url, from: middle, to: middle + 20 * Tones.blockLength, as: formats[0], facts: &facts)
    let length = Int(Tones.blockLength * 16000)
    expect(
      audio.flatMap { Tones.block(floats($0)[(10 * length)..<(11 * length)], rate: 16000) }, 310,
      what)
    if let codec = codec { expect(facts.codec, codec, "\(what): its coding") }
  }

  for (format, codec, name) in [
    (kAudioFormatMPEG4AAC, "aac", "AAC"), (kAudioFormatMPEG4AAC_HE, "aach", "HE-AAC"),
    (kAudioFormatMPEG4AAC_HE_V2, "aacp", "HE-AAC v2"), (kAudioFormatAppleLossless, "alac", "ALAC"),
  ] {
    let url = work.appendingPathComponent("odd.m4a")
    try? FileManager.default.removeItem(at: url)
    writeTones(url, blocks: blocks, format: format, channels: 2)
    await isRight(url, name, codec: codec)
    // Its name says MP3, and the player plays it.
    let named = work.appendingPathComponent("odd-\(codec).mp3")
    try! FileManager.default.copyItem(at: url, to: named)
    await isRight(named, "\(name) in a file named .mp3", codec: codec)
  }
  let mp3 = work.appendingPathComponent("odd-mp3.m4b")
  writeMp3(mp3, blocks: blocks, .constant)
  await isRight(mp3, "MP3 in a file named .m4b", codec: ".mp3")
  let flac = work.appendingPathComponent("odd.flac")
  writeTones(flac, blocks: blocks, format: kAudioFormatFLAC)
  await isRight(flac, "FLAC", codec: "flac")

  // A piece in the middle is damaged: what is around it is heard, at its own time.
  let good = work.appendingPathComponent("odd-first.m4a")
  await tableFirst(work.appendingPathComponent("book.m4b"), good)
  var bytes = try! Data(contentsOf: good)
  let at = Int(Double(bytes.count) * 0.5)
  bytes.replaceSubrange(at..<(at + 6000), with: Data(repeating: 0, count: 6000))
  let damaged = work.appendingPathComponent("odd-damaged.m4a")
  try! bytes.write(to: damaged)
  let half = 1200  // of 2400
  for (first, what) in [(half - 71, "ends in"), (half - 36, "holds"), (half, "begins in")] {
    let start = Double(first) * Tones.blockLength
    let heard = await blocksHeard(damaged, start, start + 72 * Tones.blockLength, formats[0])
    let wanted = [first, first + 36, first + 71]
    let right = zip(heard, wanted).filter { $0 == $1 }.count
    expect(heard.count, 3, "a window that \(what) a damaged piece is cut")
    expect(right >= 2, true, "a window that \(what) a damaged piece keeps its time")
  }

  // The end is missing: the player plays the part that is there.
  let short = work.appendingPathComponent("odd-short.m4a")
  try! bytes.prefix(at - 1000).write(to: short)
  let start = 200.0 * Tones.blockLength
  expect(
    await blocksHeard(short, start, start + 72 * Tones.blockLength, formats[0]), [200, 236, 271],
    "an M4B whose end is missing, before that")
  let after = await cutFailed(short, 1800 * Tones.blockLength, 1850 * Tones.blockLength)
  expect(after?.reason, .audioUnreadable, "and after it")
  expect(
    after.map {
      $0.cause.hasPrefix("AVFoundationErrorDomain ") && $0.cause.hasSuffix("; open-audio 2003334207")
    }, true,
    "with both causes: \(after?.cause ?? "none")")

  // Going to a place in an Ogg file ended the app.
  let opus = work.appendingPathComponent("odd.opus")
  try! opusTone.write(to: opus)
  var facts = AudioFacts()
  let tone = try? await SpeechWindowCutter.cut(opus, from: 1, to: 3, as: formats[0], facts: &facts)
  expect(tone.map { $0.frameLength }, 32000, "Opus")
  expect(facts.openMs != nil, true, "how long it took to open")
  facts.openMs = nil
  expect(
    facts, AudioFacts(kind: "ogg", codec: "opus", rate: 48000, channels: 1, ms: 2000), "its facts")
  expect(PlayerClock.isTrusted(opus), false, "the player's time in Opus is a guess")

  let noAudio = work.appendingPathComponent("odd-text.m4b")
  try! Data("....ftypM4B and no more".utf8).write(to: noAudio)
  facts = AudioFacts()
  _ = try? await SpeechWindowCutter.cut(noAudio, from: 0, to: 5, as: formats[0], facts: &facts)
  expect(facts.wire as? [String: String], ["kind": "mp4"], "facts of a file that cannot be opened")
  expect(AudioFacts.name(0x6162_0a63), nil, "a code that is no name")
}

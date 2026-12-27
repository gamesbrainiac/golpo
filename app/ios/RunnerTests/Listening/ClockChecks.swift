import AVFoundation

/// In which files the player's time is trusted, with a small file of each kind.
func checkClock() {
  func file(_ name: String) -> URL { work.appendingPathComponent("clock-\(name)") }
  func blocks(_ seconds: Double) -> Int { Int(seconds / Tones.blockLength) }
  let short = PlayerClock.longestVariable - 5
  let long = PlayerClock.longestVariable + 5

  func mp3(
    _ seconds: Double, _ rate: Mp3Rate, _ header: String? = nil, tag: Int = 0
  ) -> Bool {
    let url = file("a.mp3")
    writeMp3(url, blocks: blocks(seconds), rate, header: header, tag: tag)
    return PlayerClock.isTrusted(url)
  }
  expect(mp3(long, .constant), true, "constant rate without a header")
  expect(mp3(long, .constant, "Info"), true, "constant rate with a header")
  expect(mp3(3, .constant), true, "a very short one")
  expect(mp3(short, .variable, "Xing"), true, "variable rate with a header, short")
  expect(mp3(long, .variable, "Xing"), false, "variable rate with a header, long")
  expect(mp3(long, .variable, "Info"), false, "a header that is wrong about the rate")
  expect(mp3(long, .constant, "Xing"), false, "a variable rate that begins evenly")
  expect(mp3(20, .variable), false, "variable rate without a header, even short")
  // A cover: the frame that seems to be in it does not count, and it is not read.
  expect(mp3(long, .constant, tag: 700_000), true, "constant rate behind a cover")
  expect(mp3(long, .variable, "Xing", tag: 700_000), false, "variable rate behind a cover")

  func edited(_ name: String, _ edit: (inout Data) -> Void) -> Bool {
    let url = file("b.mp3")
    writeMp3(url, blocks: blocks(20), .variable, header: "Xing")
    var data = try! Data(contentsOf: url)
    edit(&data)
    try! data.write(to: url)
    return PlayerClock.isTrusted(url)
  }
  expect(edited("whole") { _ in }, true, "the file that is changed next")
  expect(edited("no table") { $0[28] = 1 }, false, "a header without its table")
  expect(
    edited("other header") {
      $0.replaceSubrange(21..<25, with: [0, 0, 0, 0])
      $0.replaceSubrange(36..<40, with: Array("VBRI".utf8))
    }, false, "a header that was not measured")

  let m4b = file("a.m4b")
  writeTones(m4b, blocks: 10, format: kAudioFormatMPEG4AAC)
  expect(PlayerClock.isTrusted(m4b), true, "M4B")
  let wav = file("a.wav")
  writeTones(wav, blocks: 10, format: kAudioFormatLinearPCM)
  expect(PlayerClock.isTrusted(wav), true, "WAV")

  let unknown = file("a.aac")
  let limit = Int(PlayerClock.longestVariable * 32000 / 8)
  try! Data(count: limit - 1).write(to: unknown)
  expect(PlayerClock.isTrusted(unknown), true, "an unknown kind, surely short")
  try! Data(count: limit + 1).write(to: unknown)
  expect(PlayerClock.isTrusted(unknown), false, "an unknown kind, perhaps long")
  try! Data().write(to: unknown)
  expect(PlayerClock.isTrusted(unknown), true, "an empty file: the cut says that it is unreadable")
  expect(PlayerClock.isTrusted(file("none.mp3")), true, "a file that cannot be opened: likewise")
}

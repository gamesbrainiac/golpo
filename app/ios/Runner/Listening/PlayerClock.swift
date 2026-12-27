import Foundation

/// Whether the player's time can be trusted in a file.
///
/// AVPlayer finds a time in an MP3 with a variable rate by a table of 100 entries in the file's
/// header, or without one by a guess, and its clock keeps that error from the first seek on. The
/// window would then be other audio than what was heard, and a "found" place a wrong one. Only the
/// start of the file is read, never all of it.
enum PlayerClock {
  /// The longest MP3 with a variable rate and a header that is trusted. The table's step grows with
  /// the length. Worst error at about 120 places of a file whose tones tell the time (Mac,
  /// 2026-12-27): 300 s 1.6 s, 420 s 1.5 s, 480 s 2.2 s, 720 s 3.3 s, 1000 s 3.3 s, 1800 s 6.4 s,
  /// 3600 s 11 s. Without a header: 188 s in 1000 s.
  static let longestVariable = 420.0

  /// How much of the audio is looked at: over ten seconds at any usual rate.
  private static let looked = 256 * 1024

  /// The fewest frames of one rate that count as a constant rate, unless the file ends before.
  private static let fewest = 200

  static func isTrusted(_ url: URL) -> Bool {
    // One that cannot be opened gets its reason from the cut.
    guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else {
      return true
    }
    defer { try? file.close() }
    func read(_ at: UInt64, _ count: Int) -> [UInt8] {
      guard (try? file.seek(toOffset: at)) != nil else { return [] }
      return [UInt8]((try? file.read(upToCount: count)) ?? Data())
    }

    let head = read(0, 12)
    // M4B and M4A have a table of every piece of audio, WAV has one rate.
    if name(head, 4) == "ftyp" || name(head, 0) == "RIFF" { return true }
    // The player guesses in Opus and Vorbis: up to 22 s off in files of five minutes (`AVAssetReader`
    // without precise timing, Mac, 2026-12-27).
    if name(head, 0) == "OggS" { return false }

    var start: UInt64 = 0
    while let tag = tagSize(read(start, 10)) { start += tag }
    let audio = read(start, looked)
    switch Mp3Start(audio, isWhole: start + UInt64(audio.count) >= size) {
    case .constant: return true
    case .variable(let seconds?): return seconds <= longestVariable
    case .variable(nil): return false
    case nil:
      // Of an unknown kind: trusted when it is short even at 32 kbit/s.
      return Double(size) * 8 / 32000 <= longestVariable
    }
  }

  private static func name(_ bytes: [UInt8], _ at: Int) -> String {
    String(decoding: bytes.dropFirst(at).prefix(4), as: UTF8.self)
  }

  /// The length of an ID3 tag, which can hold a cover of several megabytes.
  private static func tagSize(_ bytes: [UInt8]) -> UInt64? {
    guard bytes.count == 10, bytes.starts(with: Array("ID3".utf8)),
      bytes[6...9].allSatisfy({ $0 < 0x80 })
    else { return nil }
    let size = bytes[6...9].reduce(UInt64(0)) { $0 << 7 | UInt64($1) }
    return 10 + size + (bytes[5] & 0x10 != 0 ? 10 : 0)
  }

  /// What the first frames of an MP3 say; nil when it is none, or too little of it was found.
  private enum Mp3Start {
    case constant
    /// With the length its header gives, or nil without a header that has a table.
    case variable(Double?)

    init?(_ bytes: [UInt8], isWhole: Bool) {
      // Behind the tag there can be padding: the first of three frames in a row counts.
      guard
        let first = bytes.indices.prefix(64 * 1024).first(where: { at in
          guard let one = Frame(bytes, at), let two = Frame(bytes, at + one.length) else {
            return false
          }
          return Frame(bytes, at + one.length + two.length) != nil
        }), let frame = Frame(bytes, first)
      else { return nil }

      var at = first
      let header = Header(bytes, first, frame)
      if header != nil { at += frame.length }
      var count = 0
      var rates = Set<Int>()
      while let next = Frame(bytes, at) {
        rates.insert(next.bitRate)
        count += 1
        at += next.length
      }
      if case .vbri = header { self = .variable(nil); return }
      if case .xing(let isVariable, let seconds) = header, isVariable || rates.count > 1 {
        self = .variable(seconds)
        return
      }
      if rates.count > 1 { self = .variable(nil); return }
      guard count >= fewest || isWhole else { return nil }
      self = .constant
    }
  }

  /// The information an encoder puts into the first frame.
  private enum Header {
    /// `Xing` for a variable rate, `Info` for a constant one. The length is nil without a table,
    /// which leaves the player to guess.
    case xing(isVariable: Bool, seconds: Double?)
    /// Fraunhofer's kind: always a variable rate, and not measured, so not trusted.
    case vbri

    init?(_ bytes: [UInt8], _ at: Int, _ frame: Frame) {
      let tag = at + 4 + frame.sideInfo
      switch name(bytes, tag) {
      case "Xing", "Info":
        guard bytes.count >= tag + 12 else { return nil }
        let hasFramesAndTable = bytes[tag + 7] & 0b101 == 0b101
        let frames = bytes[(tag + 8)..<(tag + 12)].reduce(0) { $0 << 8 | Int($1) }
        self = .xing(
          isVariable: name(bytes, tag) == "Xing",
          seconds: hasFramesAndTable && frames > 0
            ? Double(frames * frame.samples) / Double(frame.sampleRate) : nil)
      case _ where name(bytes, at + 36) == "VBRI": self = .vbri
      default: return nil
      }
    }
  }

  /// The four bytes at the start of a Layer III frame.
  private struct Frame {
    let bitRate: Int
    let sampleRate: Int
    let samples: Int
    let length: Int
    /// How many bytes lie between the four and an encoder's information.
    let sideInfo: Int

    init?(_ bytes: [UInt8], _ at: Int) {
      guard at + 4 <= bytes.count, bytes[at] == 0xFF, bytes[at + 1] & 0xE6 == 0xE2 else {
        return nil
      }
      let version = Int(bytes[at + 1] >> 3 & 3)  // 3: MPEG-1, 2: MPEG-2, 0: MPEG-2.5
      let rate = Int(bytes[at + 2] >> 4)
      let frequency = Int(bytes[at + 2] >> 2 & 3)
      guard version != 1, (1...14).contains(rate), frequency != 3 else { return nil }
      let isFirst = version == 3
      let isMono = bytes[at + 3] >> 6 == 3
      bitRate =
        (isFirst
          ? [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
          : [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160])[rate - 1] * 1000
      sampleRate = [44100, 48000, 32000][frequency] / (isFirst ? 1 : version == 2 ? 2 : 4)
      samples = isFirst ? 1152 : 576
      length = samples / 8 * bitRate / sampleRate + Int(bytes[at + 2] >> 1 & 1)
      sideInfo = (isFirst ? (isMono ? 17 : 32) : (isMono ? 9 : 17)) + (bytes[at + 1] & 1 == 0 ? 2 : 0)
    }
  }
}

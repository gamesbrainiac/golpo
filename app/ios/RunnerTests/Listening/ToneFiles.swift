import AVFoundation

// Audio files whose content tells the time, made when the checks run: every block of eight MP3
// frames (209 ms) sounds as three tones, one for each hexadecimal digit of the block's number.
// Nothing is committed and nothing outside macOS is needed: the Mac has no MP3 encoder, so the
// frames are written here.

enum Tones {
  static let rate = 44100.0
  static let framesPerBlock = 8
  static let blockLength = Double(framesPerBlock * 1152) / rate

  /// The line of an MP3 frame's spectrum (38.3 Hz each) for a digit.
  static func line(_ place: Int, _ digit: Int) -> Int { 10 + place * 60 + digit * 3 }
  static func digits(_ block: Int) -> [Int] { [block & 15, block >> 4 & 15, block >> 8 & 15] }

  private static func frequency(_ line: Int) -> Double { (Double(line) + 0.5) * rate / 1152 }

  /// The number of the block that sounds in `samples`, or nil in silence.
  static func block(_ samples: ArraySlice<Float>, rate: Double) -> Int? {
    guard samples.contains(where: { abs($0) > 0.001 }) else { return nil }
    let x = Array(samples)
    func power(_ line: Int) -> Double {
      // The tone of one line sways by a few hertz, so its neighbours count too.
      [-10.0, 0, 10].map { offset in
        var re = 0.0
        var im = 0.0
        for i in x.indices {
          let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(x.count))
          let phase = 2 * .pi * (frequency(line) + offset) * Double(i) / rate
          re += Double(x[i]) * window * cos(phase)
          im += Double(x[i]) * window * sin(phase)
        }
        return re * re + im * im
      }.max()!
    }
    return (0..<3).reduce(0) { sum, place in
      let digit = (0..<16).max { power(line(place, $0)) < power(line(place, $1)) }!
      return sum | digit << (4 * place)
    }
  }

  /// A constant tone per block, for formats the Mac can write itself.
  static func samples(blocks: Int) -> [Float] {
    let count = framesPerBlock * 1152
    return (0..<blocks).flatMap { block -> [Float] in
      let steps = digits(block).enumerated().map {
        2 * .pi * frequency(line($0.offset, $0.element)) / rate
      }
      return (0..<count).map { i in Float(steps.reduce(0) { $0 + sin($1 * Double(i)) } * 0.2) }
    }
  }
}

/// How the bit rate of an MP3 goes.
enum Mp3Rate {
  case constant
  /// Changes from the start, and is 32 kbit/s in the first 40 percent, then 192, then 64, so that a
  /// time guessed from the size is far off.
  case variable

  func at(_ frame: Int, of total: Int) -> Int {
    if self == .constant || frame % 10 == 9 { return 64 }
    return frame * 10 < total * 4 ? 32 : frame * 10 < total * 7 ? 192 : 64
  }
}

/// An MPEG-1 Layer III file, 44.1 kHz, one channel. `header` is `Xing`, `Info` or nil for none. The
/// header's table is not right, only there: nothing here plays by it. `tag` is the size of an ID3
/// tag before the audio.
func writeMp3(
  _ url: URL, blocks: Int, _ rate: Mp3Rate, header: String? = nil, tag: Int = 0
) {
  let codes = [32: 1, 64: 5, 192: 11]
  let total = blocks * Tones.framesPerBlock
  func start(_ bitRate: Int) -> Bits {
    var bits = Bits()
    bits.add(0xFFFB, 16)  // sync, MPEG-1, layer III, no CRC
    bits.add(codes[bitRate]!, 4)
    bits.add(0, 4)  // 44.1 kHz, no padding
    bits.add(0b1100_0000, 8)  // one channel
    return bits
  }
  func fill(_ data: [UInt8], _ bitRate: Int) -> [UInt8] {
    data + [UInt8](repeating: 0, count: 144 * bitRate * 1000 / 44100 - data.count)
  }

  var file = Data()
  if tag > 0 {
    let size = (0..<4).reversed().map { UInt8(tag >> (7 * $0) & 0x7F) }
    // Holds what looks like a frame, as a cover can.
    file += Array("ID3".utf8) + [4, 0, 0] + size + [0xFF, 0xFB, 0x50, 0xC0]
    file += [UInt8](repeating: 0, count: tag - 4)
  }
  if let header = header {
    let frames = (0..<4).reversed().map { UInt8(total >> (8 * $0) & 0xFF) }
    file += fill(
      start(192).bytes + [UInt8](repeating: 0, count: 17) + Array(header.utf8) + [0, 0, 0, 5]
        + frames + (0..<100).map { UInt8($0 * 256 / 100) }, 192)
  }
  for frame in 0..<total {
    let bitRate = rate.at(frame, of: total)
    let lines = Tones.digits(frame / Tones.framesPerBlock).enumerated()
      .map { Tones.line($0.offset, $0.element) }
    let pairs = lines.max()! / 2 + 1
    let spectrum = spectrumBits(lines, pairs)
    var bits = start(bitRate)
    bits.add(0, 9 + 5 + 4)  // the frame's data begins in the frame
    for _ in 0..<2 {
      bits.add(spectrum.count, 12)
      bits.add(pairs, 9)
      bits.add(200, 8)  // gain
      bits.add(0, 4 + 1)  // no scale factors, long blocks
      bits.add(0b00001_00001_00001, 15)  // Huffman table 1 everywhere
      bits.add(0, 4 + 3 + 3)
    }
    for _ in 0..<2 { bits.values += spectrum }
    file += fill(bits.bytes, bitRate)
  }
  try! file.write(to: url)
}

/// Value 1 at each of `lines`, 0 elsewhere, in Huffman table 1 with a sign bit after each 1.
private func spectrumBits(_ lines: [Int], _ pairs: Int) -> [Bool] {
  var bits = Bits()
  for pair in 0..<pairs {
    switch (lines.contains(2 * pair), lines.contains(2 * pair + 1)) {
    case (false, false): bits.add(0b1, 1)
    case (false, true): bits.add(0b001_0, 4)
    case (true, false): bits.add(0b01_0, 3)
    case (true, true): bits.add(0b000_00, 5)
    }
  }
  return bits.values
}

private struct Bits {
  var values: [Bool] = []
  mutating func add(_ value: Int, _ count: Int) {
    for bit in stride(from: count - 1, through: 0, by: -1) { values.append(value >> bit & 1 == 1) }
  }
  var bytes: [UInt8] {
    stride(from: 0, to: values.count, by: 8).map { start in
      (0..<8).reduce(0) { $0 << 1 | (start + $1 < values.count && values[start + $1] ? 1 : 0) }
    }
  }
}

/// AAC (for `.m4b`) or PCM (for `.wav`), written by the system. `right` alone fills the second
/// channel when there are two.
func writeTones(_ url: URL, blocks: Int, format: AudioFormatID, channels: Int = 1) {
  var settings: [String: Any] = [
    AVFormatIDKey: format, AVSampleRateKey: Tones.rate, AVNumberOfChannelsKey: channels,
  ]
  if format == kAudioFormatMPEG4AAC { settings[AVEncoderBitRateKey] = 64000 }
  let samples = Tones.samples(blocks: blocks)
  let file = try! AVAudioFile(forWriting: url, settings: settings)
  let buffer = AVAudioPCMBuffer(
    pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(samples.count))!
  buffer.frameLength = buffer.frameCapacity
  for channel in 0..<channels {
    let silent = channels == 2 && channel == 0
    for i in samples.indices { buffer.floatChannelData![channel][i] = silent ? 0 : samples[i] }
  }
  try! file.write(from: buffer)
}

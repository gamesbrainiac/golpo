import AVFoundation

/// What kind of audio a window was cut from, to explain a failure: names and numbers of formats,
/// nothing that tells which file it is.
struct AudioFacts: Equatable {
  /// By the first bytes, whatever the file is called: `mp4`, `mp3`, `adts`, `flac`, `ogg`, `wav`,
  /// or `other`.
  var kind = "other"
  /// The system's name of the coding, such as `aac`, `aach` (HE-AAC), `.mp3` or `alac`.
  var codec: String?
  var rate: Int?
  var channels: Int?
  /// How much audio was read.
  var ms: Int?
  /// Size and length of the whole file, in two digits (`rough`): enough to tell a large file from a
  /// small one, and not which book it is.
  var megabytes: Int?
  var minutes: Int?
  /// How long the system took to open it.
  var openMs: Int?

  /// `value` with two digits that count, such as 1200 for 1234.5; nil when it rounds to nothing.
  static func rough(_ value: Double) -> Int? {
    guard value.isFinite, value >= 0.5, value < 1e9 else { return nil }
    let step = pow(10, max(0, floor(log10(value)) - 1))
    return Int((value / step).rounded() * step)
  }

  var wire: [String: Any] {
    var map: [String: Any] = ["kind": kind]
    map["codec"] = codec
    map["rate"] = rate
    map["channels"] = channels
    map["ms"] = ms
    map["megabytes"] = megabytes
    map["minutes"] = minutes
    map["openMs"] = openMs
    return map
  }

  /// Four letters, spaces left out; nil when it is anything else.
  static func name(_ code: UInt32) -> String? {
    let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - 8 * $0)) }
    let letters = bytes.filter { $0 != 32 }
    let isName = letters.allSatisfy {
      (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        || [45, 46].contains($0)
    }
    return isName && !letters.isEmpty ? String(decoding: letters, as: UTF8.self) : nil
  }

  static func kind(_ head: [UInt8]) -> String {
    func has(_ text: String, _ at: Int) -> Bool { head.dropFirst(at).starts(with: Array(text.utf8)) }
    if has("ftyp", 4) { return "mp4" }
    if has("fLaC", 0) { return "flac" }
    if has("OggS", 0) { return "ogg" }
    if has("RIFF", 0) { return "wav" }
    if has("ID3", 0) { return "mp3" }
    guard head.count > 1, head[0] == 0xFF else { return "other" }
    if head[1] & 0xF6 == 0xF0 { return "adts" }
    return head[1] & 0xE0 == 0xE0 ? "mp3" : "other"
  }
}

/// Cuts a few seconds out of an audiobook file, into memory only (design D2).
///
/// The time must be the player's. In an MP4 the player goes by the table in the file, and so does
/// `AVAssetReader`: also where a book was joined from parts with different formats, starts late, or
/// has pieces of odd length, whose times add up to seconds in a long book. `AudioWindowFile` counts
/// the audio itself. That is exact in every other file, where `AVAssetReader` is not: in an MP3
/// with a variable rate it cut up to 188 s away, and with precise timing it needed seconds to get
/// to a place far into a long file. In an MP4 it helps out where the other gives up, at a damaged
/// piece. Both read beside the player and never touch the audio session.
enum SpeechWindowCutter {
  /// More than this is never asked for, and would only fill the memory.
  private static let longest = 60.0

  /// The audio from `start` to `end` (seconds) as one channel in `format`. Shorter when the file
  /// ends before `end`. `facts` is filled as far as it got, also when this throws.
  static func cut(
    _ url: URL, from start: Double, to end: Double, as format: AVAudioFormat,
    facts: inout AudioFacts
  ) async throws -> AVAudioPCMBuffer {
    guard start >= 0, end > start, end - start <= longest, format.channelCount == 1 else {
      throw SpeechFailed("bad-window", reason: .audioUnreadable)
    }
    let handle: FileHandle
    let size: UInt64
    do {
      handle = try FileHandle(forReadingFrom: url)
      size = try handle.seekToEnd()
      try handle.seek(toOffset: 0)
      facts.megabytes = AudioFacts.rough(Double(size) / 1e6)
      facts.kind = AudioFacts.kind([UInt8](try handle.read(upToCount: 12) ?? Data()))
    } catch {
      throw SpeechFailed(error, reason: .audioUnreadable)
    }
    defer { try? handle.close() }

    let audio: AVAudioPCMBuffer
    if facts.kind == "mp4" {
      do {
        audio = try await byTable(url, start, end, format, &facts)
      } catch let first as SpeechFailed where first.cause != "no-audio-here" {
        guard await isOnePiece(url) else { throw first }
        do {
          audio = try byCounting(handle, size, start, end, format, &facts)
        } catch let second as SpeechFailed {
          throw first.and(second)
        }
      }
    } else {
      audio = try byCounting(handle, size, start, end, format, &facts)
    }
    try Task.checkCancellation()
    facts.ms = Int(Double(audio.frameLength) / format.sampleRate * 1000)
    return audio
  }

  private static func byCounting(
    _ handle: FileHandle, _ size: UInt64, _ start: Double, _ end: Double, _ format: AVAudioFormat,
    _ facts: inout AudioFacts
  ) throws -> AVAudioPCMBuffer {
    let began = Date()
    let file = try AudioWindowFile(handle, size: size)
    facts.openMs = SpeechTimes.ms(since: began)
    facts.codec = AudioFacts.name(file.codec)
    facts.rate = Int(file.rate)
    facts.channels = file.channels
    let samples = try file.read(
      from: Int64((start * file.rate).rounded()),
      count: Int(((end - start) * file.rate).rounded(.up)))
    return try convert(samples, file.rate, to: format)
  }

  /// Whether counting gives the player's time in this MP4: one format and no edit list that
  /// delays, cuts or moves audio. True also when the table does not say.
  private static func isOnePiece(_ url: URL) async -> Bool {
    let asset = AVURLAsset(url: url)
    guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
      let (formats, segments) = try? await track.load(.formatDescriptions, .segments)
    else { return true }
    guard formats.count <= 1, segments.count <= 1 else { return false }
    guard let map = segments.first?.timeMapping else { return true }
    // The first fractions of a second are often left out: they are the encoder's own start.
    return map.source.start.seconds < 0.15 && map.target.start.seconds < 0.01
  }

  private static func convert(_ samples: [Float], _ rate: Double, to format: AVAudioFormat) throws
    -> AVAudioPCMBuffer
  {
    let length = AVAudioFrameCount(samples.count)
    guard length > 0, let from = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
      let converter = AVAudioConverter(from: from, to: format),
      let input = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: length),
      let audio = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount((Double(length) / rate * format.sampleRate).rounded(.up)))
    else { throw SpeechFailed("no-converter", reason: .audioUnreadable) }
    input.frameLength = length
    samples.withUnsafeBufferPointer {
      input.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count)
    }
    var isGiven = false
    var problem: NSError?
    let status = converter.convert(to: audio, error: &problem) { _, state in
      state.pointee = isGiven ? .endOfStream : .haveData
      defer { isGiven = true }
      return isGiven ? nil : input
    }
    if let problem = problem { throw SpeechFailed(problem, reason: .audioUnreadable) }
    guard status != .error, audio.frameLength > 0 else {
      throw SpeechFailed("no-samples", reason: .audioUnreadable)
    }
    return audio
  }

  private static func byTable(
    _ url: URL, _ start: Double, _ end: Double, _ format: AVAudioFormat, _ facts: inout AudioFacts
  ) async throws -> AVAudioPCMBuffer {
    do {
      let began = Date()
      let asset = AVURLAsset(url: url)
      guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
        throw SpeechFailed("no-audio-track", reason: .audioUnreadable)
      }
      facts.minutes = AudioFacts.rough(try await track.load(.timeRange).end.seconds / 60)
      facts.openMs = SpeechTimes.ms(since: began)
      if let kind = try await track.load(.formatDescriptions).first {
        // HE-AAC is written as AAC with an addition; the richest reading names it.
        if let sound = CMAudioFormatDescriptionGetRichestDecodableFormat(kind)?.pointee.mASBD
          ?? CMAudioFormatDescriptionGetStreamBasicDescription(kind)?.pointee,
          sound.mSampleRate.isFinite
        {
          facts.codec = AudioFacts.name(sound.mFormatID)
          facts.rate = Int(sound.mSampleRate)
          facts.channels = Int(sound.mChannelsPerFrame)
        }
      }
      let reader = try AVAssetReader(asset: asset)
      reader.timeRange = CMTimeRange(
        start: CMTime(seconds: start, preferredTimescale: 48000),
        end: CMTime(seconds: end, preferredTimescale: 48000))
      let output = AVAssetReaderAudioMixOutput(
        audioTracks: [track],
        audioSettings: [
          AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
          AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
          AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
      guard reader.canAdd(output) else {
        throw SpeechFailed("no-reader", reason: .audioUnreadable)
      }
      reader.add(output)
      guard reader.startReading() else {
        throw reader.error.map { SpeechFailed($0, reason: .audioUnreadable) }
          ?? SpeechFailed("no-reader", reason: .audioUnreadable)
      }
      defer { reader.cancelReading() }
      // Every piece goes where its time says, so that a gap does not move what follows.
      var samples: [Float] = []
      let most = Int(((end - start) * format.sampleRate).rounded(.up))
      while let piece = output.copyNextSampleBuffer() {
        try Task.checkCancellation()
        guard let block = CMSampleBufferGetDataBuffer(piece) else { continue }
        var part = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
        let status = part.withUnsafeMutableBytes {
          CMBlockBufferCopyDataBytes(
            block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
        }
        guard status == noErr else { break }
        let time = CMSampleBufferGetPresentationTimeStamp(piece).seconds
        guard time.isFinite else { continue }
        let at = min(most, max(0, Int(((time - start) * format.sampleRate).rounded())))
        // Rounding of a sample or two is no gap.
        if at > samples.count + 2 {
          samples += [Float](repeating: 0, count: at - samples.count)
        }
        samples += part
      }
      // A decoder can give a last few milliseconds for a place after the end.
      let isNothing = samples.count < min(most, Int(format.sampleRate * 0.05))
      guard !isNothing, reader.status != .failed else {
        throw reader.error.map { SpeechFailed($0, reason: .audioUnreadable) }
          ?? SpeechFailed("no-audio-here", reason: .audioUnreadable)
      }
      return try convert(samples, format.sampleRate, to: format)
    } catch let error as SpeechFailed {
      throw error
    } catch let error as CancellationError {
      throw error
    } catch {
      throw SpeechFailed(error, reason: .audioUnreadable)
    }
  }
}

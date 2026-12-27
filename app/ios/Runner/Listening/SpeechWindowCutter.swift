import AVFoundation

/// Cuts a few seconds out of an audiobook file, into memory only (design D2).
///
/// `AVAudioFile` counts the audio itself, so a time here is exact in every file. `AVAssetReader` is
/// not used: in an MP3 with a variable rate it cuts up to minutes away, and with precise timing it
/// needs seconds to get to a place far into a long file. This reads beside the player and never
/// touches the audio session.
enum SpeechWindowCutter {
  /// How much is read at a time; a cancel is noticed in between.
  private static let chunk: AVAudioFrameCount = 32768

  /// More than this is never asked for, and would only fill the memory.
  private static let longest = 60.0

  /// The audio from `start` to `end` (seconds) as one channel in `format`. Shorter when the file
  /// ends before `end`.
  static func cut(_ url: URL, from start: Double, to end: Double, as format: AVAudioFormat) throws
    -> AVAudioPCMBuffer
  {
    guard start >= 0, end > start, end - start <= longest, format.channelCount == 1,
      let file = try? AVAudioFile(forReading: url),
      let converter = AVAudioConverter(from: file.processingFormat, to: format),
      let audio = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: frames(end - start, format.sampleRate)),
      let part = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk)
    else { throw SpeechWindowFailure.audioUnreadable }
    // Without it only the first channel would be heard.
    converter.downmix = true

    let rate = file.processingFormat.sampleRate
    file.framePosition = AVAudioFramePosition((start * rate).rounded())
    var left = frames(end - start, rate)
    // Also asked again after the end of the audio, which is no failure.
    let status = converter.convert(to: audio, error: nil) { _, state in
      if left > 0, !Task.isCancelled,
        (try? file.read(into: part, frameCount: min(left, chunk))) != nil, part.frameLength > 0
      {
        left -= min(left, part.frameLength)
        state.pointee = .haveData
        return part
      }
      left = 0
      state.pointee = .endOfStream
      return nil
    }
    try Task.checkCancellation()
    guard status != .error, audio.frameLength > 0 else { throw SpeechWindowFailure.audioUnreadable }
    return audio
  }

  private static func frames(_ seconds: Double, _ rate: Double) -> AVAudioFrameCount {
    AVAudioFrameCount((seconds * rate).rounded(.up))
  }
}

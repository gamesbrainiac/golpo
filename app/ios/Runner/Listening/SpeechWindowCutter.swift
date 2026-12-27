import AVFoundation

/// Cuts a few seconds out of an audiobook file, into memory only (design D2).
///
/// The file is opened with precise timing, as the player opens it (`JustAudioPlayerPort.sourceFor`,
/// add-playback design decision 2), so a time here is the same moment as on the player's clock.
/// Without it an MP3 with a variable rate is cut up to minutes away. It reads beside the player and
/// never touches the audio session.
enum SpeechWindowCutter {
  /// The audio from `start` to `end` (seconds) as one channel in `format`, which must be
  /// interleaved or mono PCM. Shorter when the file ends before `end`.
  static func cut(_ file: URL, from start: Double, to end: Double, as format: AVAudioFormat)
    async throws -> AVAudioPCMBuffer
  {
    guard start >= 0, end > start, format.channelCount == 1 else {
      throw SpeechWindowFailure.audioUnreadable
    }
    let asset = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
      let whole = try? await track.load(.timeRange), start < whole.end.seconds,
      let reader = try? AVAssetReader(asset: asset)
    else {
      try Task.checkCancellation()
      throw SpeechWindowFailure.audioUnreadable
    }
    let rate = format.sampleRate
    let scale = CMTimeScale(rate)
    let window = CMTimeRange(
      start: CMTime(seconds: start, preferredTimescale: scale),
      end: CMTime(seconds: end, preferredTimescale: scale))
    var settings = format.settings
    settings[AVLinearPCMIsNonInterleaved] = false
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
    guard reader.canAdd(output) else { throw SpeechWindowFailure.audioUnreadable }
    reader.add(output)
    reader.timeRange = window
    let capacity = AVAudioFrameCount((window.duration.seconds * rate).rounded(.up))
    guard let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
      reader.startReading()
    else { throw SpeechWindowFailure.audioUnreadable }
    defer { reader.cancelReading() }

    let frameSize = Int(format.streamDescription.pointee.mBytesPerFrame)
    let target = audio.mutableAudioBufferList.pointee.mBuffers.mData!
    var filled = 0
    while let sample = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      guard let data = CMSampleBufferGetDataBuffer(sample) else { continue }
      // Where these frames belong: a reader may start a little late or leave a gap.
      let time = CMSampleBufferGetPresentationTimeStamp(sample)
      let at = max(filled, Int(((time - window.start).seconds * rate).rounded()))
      let count = min(CMBlockBufferGetDataLength(data) / frameSize, Int(capacity) - at)
      if count <= 0 { continue }
      if at > filled { memset(target + filled * frameSize, 0, (at - filled) * frameSize) }
      let copied = CMBlockBufferCopyDataBytes(
        data, atOffset: 0, dataLength: count * frameSize, destination: target + at * frameSize)
      guard copied == kCMBlockBufferNoErr else { throw SpeechWindowFailure.audioUnreadable }
      filled = at + count
    }
    guard reader.status == .completed, filled > 0 else {
      throw SpeechWindowFailure.audioUnreadable
    }
    audio.frameLength = AVAudioFrameCount(filled)
    return audio
  }
}

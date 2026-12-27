import AVFoundation
import AudioToolbox

/// An audio file opened by its content, for a few seconds of it.
///
/// Not `AVAudioFile`, whose time is just as exact but which (Mac, 2026-12-27):
/// - goes by the name: an M4B, AAC, FLAC or Opus file called `.mp3`, which the player plays, could
///   not be opened. Through callbacks the system never sees a name;
/// - ends the app with an Objective-C exception when it goes to a place in an Ogg file;
/// - says nothing about why it stopped.
final class AudioWindowFile {
  /// Reads the bytes for the system. It asks for a few at a time, and in an MP3 for all up to the
  /// wanted place, so more are read at once.
  private final class Bytes {
    let handle: FileHandle
    let size: Int64
    private var ahead = [UInt8](repeating: 0, count: 256 * 1024)
    private var from: Int64 = 0
    private var held = 0

    init(_ handle: FileHandle, _ size: Int64) {
      self.handle = handle
      self.size = size
    }

    /// How many bytes were read, or nil after an error.
    func read(_ at: Int64, _ count: Int, _ to: UnsafeMutableRawPointer) -> Int? {
      if count > ahead.count {
        let got = pread(handle.fileDescriptor, to, count, off_t(at))
        return got < 0 ? nil : got
      }
      if at < from || at + Int64(count) > from + Int64(held) {
        held = 0
        let got = ahead.withUnsafeMutableBytes {
          pread(handle.fileDescriptor, $0.baseAddress, $0.count, off_t(at))
        }
        if got < 0 { return nil }
        (from, held) = (at, got)
      }
      let start = Int(at - from)
      let got = min(count, held - start)
      ahead.withUnsafeBytes { to.copyMemory(from: $0.baseAddress! + start, byteCount: got) }
      return got
    }
  }

  private let bytes: Bytes
  private let id: AudioFileID
  private let audio: ExtAudioFileRef
  /// The rate of the decoded audio.
  let rate: Double
  let channels: Int
  let codec: UInt32

  init(_ handle: FileHandle, size: UInt64) throws {
    let bytes = Bytes(handle, Int64(size))
    self.bytes = bytes
    var opened: AudioFileID?
    try Self.check(
      "open-audio",
      AudioFileOpenWithCallbacks(
        Unmanaged.passUnretained(bytes).toOpaque(),
        { client, at, count, buffer, got in
          let bytes = Unmanaged<Bytes>.fromOpaque(client).takeUnretainedValue()
          let read = bytes.read(at, Int(count), buffer)
          got.pointee = UInt32(read ?? 0)
          return read == nil ? kAudioFileUnspecifiedError : noErr
        }, nil, { Unmanaged<Bytes>.fromOpaque($0).takeUnretainedValue().size }, nil, 0, &opened))
    guard let id = opened else { throw SpeechFailed("open-audio", reason: .audioUnreadable) }
    var wrapped: ExtAudioFileRef?
    var kind = AudioStreamBasicDescription()
    var client = AudioStreamBasicDescription()
    do {
      try Self.check("open-decoder", ExtAudioFileWrapAudioFileID(id, false, &wrapped))
      guard let audio = wrapped else {
        throw SpeechFailed("open-decoder", reason: .audioUnreadable)
      }
      var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
      try Self.check(
        "audio-format",
        ExtAudioFileGetProperty(audio, kExtAudioFileProperty_FileDataFormat, &size, &kind))
      guard kind.mSampleRate > 0, (1...64).contains(kind.mChannelsPerFrame) else {
        throw SpeechFailed("audio-format", reason: .audioUnreadable)
      }
      // Whole samples of all channels in a row; `read` mixes them.
      let frame = 4 * kind.mChannelsPerFrame
      client = AudioStreamBasicDescription(
        mSampleRate: kind.mSampleRate, mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: frame,
        mFramesPerPacket: 1, mBytesPerFrame: frame, mChannelsPerFrame: kind.mChannelsPerFrame,
        mBitsPerChannel: 32, mReserved: 0)
      try Self.check(
        "audio-decoder",
        ExtAudioFileSetProperty(audio, kExtAudioFileProperty_ClientDataFormat, size, &client))
      self.audio = audio
    } catch {
      if let audio = wrapped { ExtAudioFileDispose(audio) }
      AudioFileClose(id)
      throw error
    }
    self.id = id
    rate = kind.mSampleRate
    channels = Int(kind.mChannelsPerFrame)
    codec = kind.mFormatID
  }

  deinit {
    ExtAudioFileDispose(audio)
    AudioFileClose(id)
  }

  /// `count` samples of one channel from `start`; fewer when the file ends before.
  ///
  /// A damaged piece is silence, as long as something else can be read: the player goes on after
  /// one too, and the words after it keep their time.
  func read(from start: Int64, count: Int) throws -> [Float] {
    let chunk = 8192
    var part = [Float](repeating: 0, count: chunk * channels)
    var out: [Float] = []
    out.reserveCapacity(count)
    var damage: SpeechFailed?
    var isRead = false
    var failed = ExtAudioFileSeek(audio, start)
    while out.count < count {
      try Task.checkCancellation()
      let wanted = min(chunk, count - out.count)
      var got = UInt32(wanted)
      if failed == noErr {
        failed = part.withUnsafeMutableBytes { bytes in
          var list = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(
              mNumberChannels: UInt32(channels), mDataByteSize: UInt32(wanted * channels * 4),
              mData: bytes.baseAddress))
          return ExtAudioFileRead(audio, &got, &list)
        }
      }
      if failed != noErr {
        damage = damage ?? SpeechFailed("read-audio", failed, reason: .audioUnreadable)
        out.append(contentsOf: repeatElement(0, count: wanted))
        failed = ExtAudioFileSeek(audio, start + Int64(out.count))
        continue
      }
      if got == 0 { break }
      isRead = true
      for frame in 0..<Int(got) {
        var sum: Float = 0
        for channel in 0..<channels { sum += part[frame * channels + channel] }
        // Half of all channels: the mean of two, and a voice in the middle one of six stays loud.
        out.append(channels == 1 ? sum : max(-1, min(1, sum / 2)))
      }
    }
    guard isRead else { throw damage ?? SpeechFailed("no-audio-here", reason: .audioUnreadable) }
    return out
  }

  private static func check(_ step: StaticString, _ status: OSStatus) throws {
    if status != noErr { throw SpeechFailed(step, status, reason: .audioUnreadable) }
  }
}

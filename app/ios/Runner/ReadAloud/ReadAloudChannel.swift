import Flutter

/// Channel `me.nafiulis.golpo/read_aloud`, the same as `ReadAloudChannel.kt`:
///
/// - `speak(id, language, pieces)`: answers when it is over, with a `ReadingEnd`. It ends the
///   reading before it.
/// - `stop(id)`: ends that reading; another id does nothing.
///
/// Method channel handlers run on the main thread.
enum ReadAloudChannel {
  private static var running: (id: Int, reader: SummaryReader)?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "me.nafiulis.golpo/read_aloud", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any] ?? [:]
      let id = arguments["id"] as? Int
      switch call.method {
      case "speak":
        running?.reader.stop()
        guard let id = id, let language = arguments["language"] as? String,
          let pieces = arguments["pieces"] as? [String]
        else {
          result(ReadingEnd.failed.rawValue)
          return
        }
        let reader = SummaryReader { end in
          running = nil
          result(end.rawValue)
        }
        running = (id, reader)
        reader.read(pieces, voice: VoiceChoice.voice(for: language))
      case "stop":
        if let now = running, now.id == id { now.reader.stop() }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

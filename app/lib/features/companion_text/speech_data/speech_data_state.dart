import 'package:flutter/foundation.dart';
import 'package:golpo/features/companion_text/speech_data/speech_data_catalog.dart';

/// Where the speech data of one language stands.
@immutable
sealed class SpeechDataState {
  const SpeechDataState();
}

/// It is not on the device and nothing is going on.
final class SpeechDataMissing extends SpeechDataState {
  const SpeechDataMissing();
}

/// The question is open.
final class SpeechDataAsking extends SpeechDataState {
  const SpeechDataAsking();
}

/// The listener agreed, and the download waits for a network it may use.
final class SpeechDataWaiting extends SpeechDataState {
  const SpeechDataWaiting({required this.forWifi});

  /// Whether it waits for Wi-Fi ("Download over Wi-Fi only"); otherwise for
  /// any connection.
  final bool forWifi;
}

/// It is being downloaded, or checked and unpacked.
final class SpeechDataLoading extends SpeechDataState {
  const SpeechDataLoading({
    required this.doneBytes,
    required this.totalBytes,
    this.preparing = false,
  });

  final int doneBytes;
  final int totalBytes;

  /// Whether a file has arrived and is checked and unpacked now.
  final bool preparing;

  /// 0 to 1.
  double get fraction =>
      totalBytes <= 0 ? 0 : (doneBytes / totalBytes).clamp(0, 1).toDouble();
}

/// It can be used.
final class SpeechDataReady extends SpeechDataState {
  const SpeechDataReady({required this.bytes, required this.paths});

  /// What it takes up on the device.
  final int bytes;

  /// Never log or show these.
  final SpeechDataPaths paths;
}

/// It did not work; the listener can try again.
final class SpeechDataFailed extends SpeechDataState {
  const SpeechDataFailed(this.reason);

  final SpeechDataFailure reason;
}

/// Why there is no speech data. No detail goes with it: a path or an address
/// has no place in a message or a log.
enum SpeechDataFailure {
  /// The connection failed, several times in a row.
  network,

  /// The server does not hand the file out.
  source,

  /// What arrived is not the expected file. It has been deleted.
  changed,

  /// The device has too little free space.
  storageFull,

  /// The device could not write or read the files.
  device,
}

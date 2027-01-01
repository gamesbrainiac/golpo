import 'package:flutter/foundation.dart';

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

/// It is there. `SpeechData.checkedPaths` leads to the files.
final class SpeechDataReady extends SpeechDataState {
  const SpeechDataReady({required this.bytes});

  /// What it takes up on the device.
  final int bytes;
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
  network(mayPass: true),

  /// No connection that keeps the rules: a wrong certificate, a private
  /// address, a redirect to an unencrypted one. Often the network in use.
  unsafe(mayPass: true),

  /// The server does not hand the file out.
  source(mayPass: true),

  /// What arrived is not the expected file. It has been deleted.
  changed,

  /// The files on the device were no longer right. They have been deleted.
  damaged,

  /// The device has too little free space.
  storageFull,

  /// The device could not write or read the files.
  device,

  /// The device refused to delete all of it. Only another removal helps.
  notDeleted;

  const SpeechDataFailure({this.mayPass = false});

  /// Whether the download goes on by itself at the next start.
  final bool mayPass;
}

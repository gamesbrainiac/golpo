import 'dart:async';

import 'package:flutter/services.dart';

import 'incoming_files.dart';

/// The method channel `IncomingFilesChannel.kt` answers on (Android only).
const incomingFilesChannelName = 'me.nafiulis.golpo/incoming_files';

/// [IncomingFilesPort] over the activity's channel: `takeInitial` asks for the
/// files the launching intent carried, and the platform calls `incoming` for
/// each later share or open-in.
final class MethodChannelIncomingFiles implements IncomingFilesPort {
  /// Creates the adapter; [channel] is a seam for tests.
  MethodChannelIncomingFiles({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(incomingFilesChannelName) {
    _channel.setMethodCallHandler(_onCall);
  }

  final MethodChannel _channel;
  final _arrivals = StreamController<List<IncomingFile>>.broadcast();

  @override
  Stream<List<IncomingFile>> get arrivals => _arrivals.stream;

  @override
  Future<List<IncomingFile>> takeInitial() async {
    try {
      return _filesOf(
        await _channel.invokeMethod<List<Object?>>('takeInitial'),
      );
    } on MissingPluginException {
      // An engine without an activity (the media service's) has no handler.
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method != 'incoming') throw MissingPluginException();
    final files = _filesOf(call.arguments as List<Object?>?);
    if (files.isNotEmpty) _arrivals.add(files);
    return null;
  }

  static List<IncomingFile> _filesOf(List<Object?>? raw) => [
    for (final item in raw ?? const <Object?>[])
      if (item is Map && item['uri'] is String)
        IncomingFile(
          uri: item['uri']! as String,
          mimeType: item['mimeType'] as String?,
        ),
  ];
}

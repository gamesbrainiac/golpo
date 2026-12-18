import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'incoming_files.dart';
import 'method_channel_incoming_files.dart';

/// The platform's shared and opened files: the real method channel; tests
/// override it with a fake. iOS hands open-in files over the same channel
/// (`AppDelegate.swift`), as copies of the file under the app's `Inbox`.
final incomingFilesProvider = Provider<IncomingFilesPort>(
  (ref) => MethodChannelIncomingFiles(),
);

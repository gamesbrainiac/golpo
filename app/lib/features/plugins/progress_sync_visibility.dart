import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo_core/golpo_core.dart';

/// Whether the app shows the progress sync capability (the chip, the
/// "What this plugin can access" line, the install and update lines).
///
/// It stays `false` while nothing in the app runs progress sync: no screen
/// may promise "save your listening progress with its service" until it
/// does. Set it to `true` only once the app constructs and runs
/// `ProgressSyncService` (the sync is then wired to the library and the
/// service is on the start-up path). Hiding the line never hides a domain,
/// an account, credit spending or a text permission: those stay on screen.
const progressSyncAvailable = false;

/// Whether progress sync is shown to the user. Overridden in tests with
/// `true` to prove the line comes back.
final progressSyncShownProvider = Provider<bool>(
  (ref) => progressSyncAvailable,
);

/// Whether [c] is shown to the user. Every capability is, except progress
/// sync while [progressSyncShown] is `false`.
bool isCapabilityShown(PluginCapability c, {required bool progressSyncShown}) =>
    c != PluginCapability.progressSync || progressSyncShown;

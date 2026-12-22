import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/platform/storage/free_space.dart';

/// The app's free-space probe. Downloads read it through
/// `downloadsOptionsProvider`. The companion text service is not composed in
/// the app yet: its composition must pass `freeSpaceBytes: () =>
/// ref.read(freeSpaceProbeProvider).freeBytes(storageRoot.path)` to
/// `TextIngestPipeline` (task TXT wiring). Tests override it with a
/// [FakeFreeSpaceProbe].
final freeSpaceProbeProvider = Provider<DeviceFreeSpace>((ref) {
  final probe = ChannelFreeSpaceProbe();
  final observer = _ResumeObserver(probe.invalidate);
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  return probe;
});

/// Free space may have changed while the app was in the background: forget
/// the cached figure and let waiting downloads look again.
final class _ResumeObserver with WidgetsBindingObserver {
  _ResumeObserver(this._onResume);

  final void Function() _onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onResume();
  }
}

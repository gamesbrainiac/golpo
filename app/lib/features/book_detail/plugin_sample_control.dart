/// The sample control of the plugin book detail screen (task SRD-211): one
/// labelled text button (Play sample / Pause sample / Sample unavailable), a
/// Stop button and the elapsed time while a sample is loaded. Plain text,
/// 48 pt targets (the spec asks for 44). Shown only for a `sampleUrl` the
/// gateway validated AND that is on the plugin's allowlist; otherwise this
/// widget builds nothing.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/plugin_sample_preview.dart';
import 'package:golpo/features/player/player_announcer.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

const pluginSampleControlKey = ValueKey('plugin-sample-control');
const pluginSampleButtonKey = ValueKey('plugin-sample-button');
const pluginSampleStopKey = ValueKey('plugin-sample-stop');
const pluginSampleTimeKey = ValueKey('plugin-sample-time');

const double _target = 48;

/// The words of the sample control.
abstract final class SampleText {
  static const play = 'Play sample';
  static const pause = 'Pause sample';
  static const loading = 'Loading sample';
  static const unavailable = 'Sample unavailable';
  static const stop = 'Stop';
  static const stopSpoken = 'Stop sample';

  /// "Play sample of Dracula" (the spoken label).
  static String playOf(String title) => 'Play sample of $title';

  /// "0:12 of 0:30", or "0:12" while the length is unknown.
  static String time(Duration position, Duration? length) {
    final p = _clock(position);
    return length == null ? p : '$p of ${_clock(length)}';
  }

  static String _clock(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

/// Builds nothing until [allowlist] resolves and allows [url].
class PluginSampleControl extends ConsumerWidget {
  const PluginSampleControl({
    required this.pluginId,
    required this.title,
    required this.url,
    required this.allowlist,
    required this.loader,
    super.key,
  });

  /// Whose sample it is.
  final String pluginId;

  /// The book title, for the spoken label.
  final String title;
  final Uri? url;

  /// The plugin's own allowlist (null: unknown, so no sample).
  final Future<DomainAllowlist?> allowlist;

  /// Used instead of streaming when the plugin may contact any website.
  final SampleLoader loader;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sample = url;
    if (sample == null) return const SizedBox.shrink();
    final gate = ref.watch(sampleBookGateProvider);
    final book = gate.value;
    if (book == null) return const SizedBox.shrink();
    return FutureBuilder<DomainAllowlist?>(
      future: allowlist,
      builder: (context, snapshot) => sampleUrlAllowed(sample, snapshot.data)
          ? _SampleBody(
              key: pluginSampleControlKey,
              pluginId: pluginId,
              title: title,
              url: sample,
              gate: book,
              loader: snapshot.data!.allowsAnyHost ? loader : null,
            )
          : const SizedBox.shrink(),
    );
  }
}

class _SampleBody extends ConsumerStatefulWidget {
  const _SampleBody({
    required this.pluginId,
    required this.title,
    required this.url,
    required this.gate,
    required this.loader,
    super.key,
  });

  final String pluginId;
  final String title;
  final Uri url;
  final SampleBookGate gate;
  final SampleLoader? loader;

  @override
  ConsumerState<_SampleBody> createState() => _SampleBodyState();
}

class _SampleBodyState extends ConsumerState<_SampleBody>
    with WidgetsBindingObserver {
  late final SamplePreview _preview = SamplePreview(
    backendFactory: ref.read(sampleBackendFactoryProvider),
    gate: widget.gate,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _preview.state.addListener(_phaseChanged);
  }

  SamplePhase _phase = SamplePhase.idle;

  /// "Sample unavailable" is said once, when the sample fails (not on every
  /// rebuild of the control).
  void _phaseChanged() {
    final phase = _preview.state.value.phase;
    final failedNow = phase == SamplePhase.failed && _phase != phase;
    final opened = phase == SamplePhase.playing || phase == SamplePhase.failed;
    if (widget.loader == null && _phase == SamplePhase.loading && opened) {
      ref.read(streamedSampleLogProvider)(
        widget.pluginId,
        widget.url,
        played: phase == SamplePhase.playing,
      );
    }
    _phase = phase;
    if (failedNow && mounted) {
      announceToScreenReader(context, SampleText.unavailable);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Going to the background (not a passing `inactive`) ends the sample.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_preview.appHidden());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preview.state.removeListener(_phaseChanged);
    _preview.dispose();
    super.dispose();
  }

  void _tap(SampleState s) {
    switch (s.phase) {
      case SamplePhase.idle || SamplePhase.failed:
        unawaited(_preview.play(widget.url, loader: widget.loader));
      case SamplePhase.playing:
        unawaited(_preview.pause());
      case SamplePhase.paused:
        unawaited(_preview.resume());
      case SamplePhase.loading:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SampleState>(
      valueListenable: _preview.state,
      builder: (context, s, _) {
        final visible = switch (s.phase) {
          SamplePhase.idle => SampleText.play,
          SamplePhase.loading => SampleText.loading,
          SamplePhase.playing => SampleText.pause,
          SamplePhase.paused => SampleText.play,
          SamplePhase.failed => SampleText.unavailable,
        };
        final spoken = switch (s.phase) {
          SamplePhase.idle ||
          SamplePhase.paused => SampleText.playOf(widget.title),
          _ => visible,
        };
        const style = ButtonStyle(
          minimumSize: WidgetStatePropertyAll(Size(_target, _target)),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Semantics(
                key: pluginSampleButtonKey,
                button: true,
                label: spoken,
                excludeSemantics: true,
                enabled: s.phase != SamplePhase.loading,
                onTap: s.phase == SamplePhase.loading ? null : () => _tap(s),
                child: TextButton(
                  onPressed: s.phase == SamplePhase.loading
                      ? null
                      : () => _tap(s),
                  style: style,
                  child: Text(visible),
                ),
              ),
              if (s.active)
                Semantics(
                  button: true,
                  label: SampleText.stopSpoken,
                  excludeSemantics: true,
                  onTap: () => unawaited(_preview.stop()),
                  child: TextButton(
                    key: pluginSampleStopKey,
                    onPressed: () => unawaited(_preview.stop()),
                    style: style,
                    child: const Text(SampleText.stop),
                  ),
                ),
              if (s.active)
                Text(
                  SampleText.time(s.position, s.duration),
                  key: pluginSampleTimeKey,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
            ],
          ),
        );
      },
    );
  }
}

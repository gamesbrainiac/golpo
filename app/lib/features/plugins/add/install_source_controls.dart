import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart' show golpoStoreSafe;
import 'package:material_ui/material_ui.dart';

/// Keys of the controls, for tests.
const installUrlFieldKey = ValueKey('install-url-field');
const installUrlButtonKey = ValueKey('install-url-button');
const installQrButtonKey = ValueKey('install-qr-button');
const installFileButtonKey = ValueKey('install-file-button');
const installResultKey = ValueKey('install-result');

const double _minTarget = 48;

/// The link entry points of the Add plugin screen: a package URL field, a QR
/// scan button (only when a scanner is available) and a package file button.
/// Shown only outside App Store-safe mode; the screen decides that, and the
/// compile-time flag removes the controls from store builds as well.
class InstallSourceControls extends ConsumerStatefulWidget {
  const InstallSourceControls({super.key});

  @override
  ConsumerState<InstallSourceControls> createState() =>
      _InstallSourceControlsState();
}

class _InstallSourceControlsState extends ConsumerState<InstallSourceControls> {
  final _url = TextEditingController();
  var _busy = false;
  String? _message;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _run(Future<PluginInstallResult?> Function() body) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    PluginInstallResult? result;
    try {
      result = await body();
    } on Object {
      result = const PluginInstallResult(
        'Something went wrong. Nothing was installed.',
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = result?.message;
      if (result?.installed ?? false) _url.clear();
    });
  }

  Future<void> _installUrl(String text) =>
      _run(() => ref.read(pluginInstallEntryProvider).installFromUrl(text));

  Future<void> _scan() => _run(() async {
    final text = await ref.read(pluginQrScannerProvider)!.scan();
    if (text == null) return null;
    return ref.read(pluginInstallEntryProvider).installFromUrl(text);
  });

  Future<void> _pickFile() => _run(() async {
    final picker = ref.read(pluginPackagePickerProvider);
    final file = await picker.pick();
    if (file == null) return null;
    try {
      return await ref.read(pluginInstallEntryProvider).installFromFile(file);
    } finally {
      await picker.discard(file);
    }
  });

  @override
  Widget build(BuildContext context) {
    if (golpoStoreSafe) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final palette = theme.extension<GolpoPalette>() ?? GolpoPalette.dark;
    final hasScanner = ref.watch(pluginQrScannerProvider) != null;
    final message = _message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: GolpoSpacing.xl),
        TextField(
          key: installUrlFieldKey,
          controller: _url,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Plugin package link',
            hintText: 'https://',
          ),
          onSubmitted: (v) => unawaited(_installUrl(v)),
        ),
        const SizedBox(height: GolpoSpacing.md),
        FilledButton(
          key: installUrlButtonKey,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(_minTarget),
          ),
          onPressed: _busy ? null : () => unawaited(_installUrl(_url.text)),
          child: const Text('Install from link'),
        ),
        if (hasScanner) ...[
          const SizedBox(height: GolpoSpacing.md),
          OutlinedButton(
            key: installQrButtonKey,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(_minTarget),
            ),
            onPressed: _busy ? null : () => unawaited(_scan()),
            child: const Text('Scan a QR code'),
          ),
        ],
        const SizedBox(height: GolpoSpacing.md),
        OutlinedButton(
          key: installFileButtonKey,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(_minTarget),
          ),
          onPressed: _busy ? null : () => unawaited(_pickFile()),
          child: const Text('Choose a package file'),
        ),
        if (_busy)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              label: 'Checking the plugin',
              child: const LinearProgressIndicator(),
            ),
          ),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: GolpoSpacing.md),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                key: installResultKey,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: palette.muted,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

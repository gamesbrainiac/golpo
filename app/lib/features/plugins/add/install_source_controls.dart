import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/theme/golpo_palette.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show ReleaseAsset, RepositoryRelease, golpoStoreSafe;
import 'package:material_ui/material_ui.dart';

/// Keys of the controls, for tests.
const installUrlFieldKey = ValueKey('install-url-field');
const installUrlButtonKey = ValueKey('install-url-button');
const installQrButtonKey = ValueKey('install-qr-button');
const installFileButtonKey = ValueKey('install-file-button');
const installResultKey = ValueKey('install-result');
const installRetryKey = ValueKey('install-retry');
const installChooserKey = ValueKey('install-chooser');

/// Key of the chooser button of the package called [name].
ValueKey<String> installChoiceKey(String name) =>
    ValueKey('install-choice-$name');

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
  PluginInstallResult? _result;
  String? _lastLink;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _run(Future<PluginInstallResult?> Function() body) async {
    setState(() {
      _busy = true;
      _result = null;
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
      _result = result;
      if (result?.installed ?? false) _url.clear();
    });
  }

  Future<void> _installUrl(String text) {
    _lastLink = text;
    return _run(
      () => ref.read(pluginInstallEntryProvider).installFromUrl(text),
    );
  }

  Future<void> _installAsset(RepositoryRelease release, ReleaseAsset asset) =>
      _run(
        () => ref
            .read(pluginInstallEntryProvider)
            .installFromRelease(release, asset),
      );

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
    final result = _result;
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
            labelText: 'Plugin package, manifest or repository link',
            hintText: 'https://github.com/owner/repository',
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
        if (result != null) ..._resultViews(result, theme, palette),
      ],
    );
  }

  List<Widget> _resultViews(
    PluginInstallResult result,
    ThemeData theme,
    GolpoPalette palette,
  ) {
    final release = result.release;
    return [
      Padding(
        padding: const EdgeInsets.only(top: GolpoSpacing.md),
        child: Semantics(
          liveRegion: true,
          container: true,
          label: result.semanticsLabel,
          excludeSemantics: result.semanticsLabel != null,
          child: Text(
            result.message,
            key: installResultKey,
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.muted),
          ),
        ),
      ),
      if (result.canRetry)
        Padding(
          padding: const EdgeInsets.only(top: GolpoSpacing.md),
          child: FilledButton(
            key: installRetryKey,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(_minTarget),
            ),
            onPressed: _busy || _lastLink == null
                ? null
                : () => unawaited(_installUrl(_lastLink!)),
            child: const Text('Try again'),
          ),
        ),
      if (release != null)
        Column(
          key: installChooserKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final asset in release.assets)
              Padding(
                padding: const EdgeInsets.only(top: GolpoSpacing.md),
                child: OutlinedButton(
                  key: installChoiceKey(asset.name),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(_minTarget),
                  ),
                  onPressed: _busy
                      ? null
                      : () => unawaited(_installAsset(release, asset)),
                  child: Semantics(
                    label:
                        'Install ${asset.name} from release ${release.version}',
                    excludeSemantics: true,
                    child: Text(asset.name),
                  ),
                ),
              ),
          ],
        ),
    ];
  }
}

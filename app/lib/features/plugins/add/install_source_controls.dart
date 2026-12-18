import 'dart:async';
import 'dart:io';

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
  Future<void> Function()? _retry;
  final _resultFocus = FocusNode(debugLabel: 'install result');

  /// The shared `manifest.json` kept while its bundle can be picked again
  /// (Retry); deleted when the install ends otherwise.
  File? _heldManifest;
  PluginPackagePicker? _heldPicker;

  @override
  void dispose() {
    _url.dispose();
    _resultFocus.dispose();
    unawaited(_dropManifest());
    super.dispose();
  }

  Future<void> _dropManifest() async {
    final file = _heldManifest;
    final picker = _heldPicker;
    _heldManifest = null;
    _heldPicker = null;
    if (file != null && picker != null) await picker.discard(file);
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
    if (!(result?.canRetry ?? false)) await _dropManifest();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = result;
      if (result?.installed ?? false) _url.clear();
    });
    // A failed install is announced and, for a screen reader, focused.
    if (result != null && !result.installed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resultFocus.requestFocus();
      });
    }
  }

  Future<void> _installUrl(String text) {
    unawaited(_dropManifest());
    _retry = () => _installUrl(text);
    return _run(
      () => ref.read(pluginInstallEntryProvider).installFromUrl(text),
    );
  }

  Future<void> _installAsset(RepositoryRelease release, ReleaseAsset asset) {
    unawaited(_dropManifest());
    return _run(
      () => ref
          .read(pluginInstallEntryProvider)
          .installFromRelease(release, asset),
    );
  }

  Future<void> _scan() => _run(() async {
    await _dropManifest();
    final text = await ref.read(pluginQrScannerProvider)!.scan();
    if (text == null) return null;
    return ref.read(pluginInstallEntryProvider).installFromUrl(text);
  });

  Future<void> _pickFile() => _run(() async {
    await _dropManifest();
    final picker = ref.read(pluginPackagePickerProvider);
    final file = await picker.pick();
    if (file == null) return null;
    if (isManifestFile(file)) {
      // A shared manifest.json: its bundle is the next file to pick, and
      // Retry asks for the bundle again.
      _heldManifest = file;
      _heldPicker = picker;
      _retry = () => _run(() => _pickBundle(file));
      return _pickBundle(file);
    }
    try {
      return await ref.read(pluginInstallEntryProvider).installFromFile(file);
    } finally {
      await picker.discard(file);
    }
  });

  /// Asks for the bundle file of the manifest [manifest] and installs the
  /// pair. Null when the user backed out of the picker.
  Future<PluginInstallResult?> _pickBundle(File manifest) async {
    final bundlePicker = ref.read(pluginBundlePickerProvider);
    final bundle = await bundlePicker.pick();
    if (bundle == null) return null;
    try {
      return await ref
          .read(pluginInstallEntryProvider)
          .installFromManifestFile(manifest, bundle);
    } finally {
      await bundlePicker.discard(bundle);
    }
  }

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
        child: Focus(
          focusNode: _resultFocus,
          child: Semantics(
            liveRegion: true,
            container: true,
            label: result.semanticsLabel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  excluding: result.semanticsLabel != null,
                  child: Text(
                    result.message,
                    key: installResultKey,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: palette.muted,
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
                      onPressed: _busy || _retry == null
                          ? null
                          : () => unawaited(_retry!()),
                      child: Text(result.retryLabel),
                    ),
                  ),
              ],
            ),
          ),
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

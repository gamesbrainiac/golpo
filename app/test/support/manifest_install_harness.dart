// Shared by manifest_file_install_test.dart and the "Manifest link entry is
// accessible" widget steps: the install controls of the Add plugin screen over
// a fake install, fake file pickers and a fake manifest source. No network, no
// real files.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

/// A link used by the link flows of the tests.
const manifestTestLink =
    'https://cdn.example.org/acme/store-plugin/manifest.json';

/// A fake picker: hands out [files] one per call, then null (the user backed
/// out), and records what was discarded.
final class FakeManifestPicker implements PluginPackagePicker {
  FakeManifestPicker(Iterable<File?> files) : _files = List.of(files);

  final List<File?> _files;
  var picks = 0;
  final discarded = <File>[];

  @override
  Future<File?> pick() async {
    picks++;
    return _files.isEmpty ? null : _files.removeAt(0);
  }

  @override
  Future<void> discard(File file) async => discarded.add(file);
}

/// What the fake install saw and what it answers.
final class ManifestRig {
  final installed = <InstallSource>[];
  final manifestLinks = <Uri>[];
  final filePairs = <(File, File)>[];
  InstallOutcome? outcome = const InstallCancelled(
    InstallCancelReason.declined,
    InstallStage.consent,
  );
}

PackageInvalid manifestInvalid(PackageErrorCode code) =>
    PackageInvalid([PackageError(code)], unpacked: true);

PluginInstallEntry manifestEntry(
  ManifestRig rig, {
  bool storeSafe = false,
  bool withFileSource = true,
}) => PluginInstallEntry(
  storeSafe: storeSafe,
  consent: (r) async => ConsentDecision.decline,
  manifestSource: (url) {
    rig.manifestLinks.add(url);
    return ManifestLinkSource(url.toString(), fetcher: PackageFetcher());
  },
  manifestFileSource: withFileSource
      ? (manifest, bundle) {
          rig.filePairs.add((manifest, bundle));
          return ManifestFileSource.bytes(
            manifest: const [],
            bundle: const [],
            manifestName: manifest.uri.pathSegments.last,
          );
        }
      : null,
  install: (source, consent) async {
    rig.installed.add(source);
    return rig.outcome;
  },
);

/// A file that exists (the system temp directory itself is a path, so use a
/// real created file).
File existingFile(String name) {
  final dir = Directory.systemTemp.createTempSync('manifest-test');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/$name')..writeAsStringSync('x');
}

/// A path that names no file.
File missingFile(String name) =>
    File('${Directory.systemTemp.path}/gone/$name');

Future<void> pumpManifestControls(
  WidgetTester tester,
  PluginInstallEntry entry, {
  PluginPackagePicker? picker,
  PluginPackagePicker? bundlePicker,
  bool dark = true,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        pluginInstallEntryProvider.overrideWithValue(entry),
        if (picker != null)
          pluginPackagePickerProvider.overrideWithValue(picker),
        if (bundlePicker != null)
          pluginBundlePickerProvider.overrideWithValue(bundlePicker),
      ],
      child: MaterialApp(
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: page!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: RepaintBoundary(
              key: ValueKey('golden-area'),
              child: ColoredBox(
                color: Colors.transparent,
                child: InstallSourceControls(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Pastes the manifest link and installs from it.
Future<void> installFromManifestLink(WidgetTester tester) async {
  await tester.enterText(find.byKey(installUrlFieldKey), manifestTestLink);
  await tester.tap(find.byKey(installUrlButtonKey));
  await tester.pumpAndSettle();
}

/// Picks `manifest.json` in the file picker; the bundle picker follows.
Future<void> installFromManifestFilePick(WidgetTester tester) async {
  await tester.tap(find.byKey(installFileButtonKey));
  await tester.pumpAndSettle();
}

/// The words of the error shown under the controls.
String manifestErrorText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(installResultKey)).data!;

/// The outcome the host gives for each plain message of the manifest states.
InstallOutcome? manifestOutcomeFor(String message) {
  if (message == bundleMissingMessage) {
    return manifestInvalid(PackageErrorCode.packageBundleMissing);
  }
  if (message == bundleOtherHostMessage) {
    return manifestInvalid(PackageErrorCode.packageBundleOtherHost);
  }
  if (message == damagedPackageMessage) {
    return manifestInvalid(PackageErrorCode.packageHashMismatch);
  }
  if (message == PackageFetchFailure.unavailable.userMessage) {
    return const PackageDownloadRefused(PackageFetchFailure.unavailable);
  }
  throw ArgumentError('no manifest outcome for "$message"');
}

// State of the running "Manifest link entry is accessible" scenario.
SemanticsHandle? manifestScreenReader;
String? manifestScenarioMessage;

/// Turns the screen reader off; the last step of the scenario calls it (a test
/// that ends holding the semantics tree fails).
void releaseManifestScreenReader() {
  manifestScreenReader?.dispose();
  manifestScreenReader = null;
}

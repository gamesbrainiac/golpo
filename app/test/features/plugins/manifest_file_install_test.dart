// Installing from a shared manifest.json (task 6.16 of add-plugin-runtime; spec
// "Install from a manifest link or manifest file"): picking a manifest.json
// asks for its bundle file and installs the pair; the error states (bundle
// missing, bundle does not match, bundle on another host, offline) show their
// plain message with a screen reader label, Retry where trying again can help,
// focus on the message, 44 pt targets and no overflow at 200% text scale. No
// network, no real install: the sources and the install are fakes.
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/plugins/manifest_file_install_test.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/manifest_install_harness.dart';

void main() {
  const forcedSafe = golpoStoreSafe;

  group('manifest file install', skip: forcedSafe, () {
    testWidgets('a picked manifest.json asks for the bundle and installs', (
      tester,
    ) async {
      final rig = ManifestRig();
      final manifest = missingFile('manifest.json');
      final bundle = existingFile('plugin.js');
      final picker = FakeManifestPicker([manifest]);
      final bundlePicker = FakeManifestPicker([bundle]);
      await pumpManifestControls(
        tester,
        manifestEntry(rig),
        picker: picker,
        bundlePicker: bundlePicker,
      );
      await installFromManifestFilePick(tester);
      expect(picker.picks, 1);
      expect(bundlePicker.picks, 1);
      expect(rig.filePairs.single, (manifest, bundle));
      expect(rig.installed.single, isA<ManifestFileSource>());
      expect(rig.installed.single.kind, InstallSourceKind.file);
      expect(rig.installed.single.origin, 'manifest.json');
      expect(picker.discarded, [manifest]);
      expect(bundlePicker.discarded, [bundle]);
    });

    testWidgets('backing out of the bundle picker installs nothing', (
      tester,
    ) async {
      final rig = ManifestRig();
      final manifest = missingFile('manifest.json');
      final picker = FakeManifestPicker([manifest]);
      await pumpManifestControls(
        tester,
        manifestEntry(rig),
        picker: picker,
        bundlePicker: FakeManifestPicker([null]),
      );
      await installFromManifestFilePick(tester);
      expect(rig.installed, isEmpty);
      expect(find.byKey(installResultKey), findsNothing);
      expect(picker.discarded, [manifest]);
    });

    testWidgets('a .golpo file never asks for a bundle', (tester) async {
      final rig = ManifestRig();
      final bundlePicker = FakeManifestPicker([]);
      await pumpManifestControls(
        tester,
        manifestEntry(rig),
        picker: FakeManifestPicker([missingFile('store.golpo')]),
        bundlePicker: bundlePicker,
      );
      await installFromManifestFilePick(tester);
      expect(bundlePicker.picks, 0);
      expect(rig.filePairs, isEmpty);
      expect(rig.installed.single, isA<PackageFileSource>());
    });

    testWidgets('a bundle that is not found offers Retry, which asks again', (
      tester,
    ) async {
      final rig = ManifestRig();
      final manifest = missingFile('manifest.json');
      final bundle = existingFile('plugin.js');
      final picker = FakeManifestPicker([manifest]);
      final bundlePicker = FakeManifestPicker([
        missingFile('plugin.js'),
        bundle,
      ]);
      await pumpManifestControls(
        tester,
        manifestEntry(rig),
        picker: picker,
        bundlePicker: bundlePicker,
      );
      await installFromManifestFilePick(tester);
      expect(manifestErrorText(tester), bundleMissingMessage);
      expect(rig.installed, isEmpty);
      expect(find.byKey(installRetryKey), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The manifest is kept for Retry, not asked for again.
      expect(picker.discarded, isEmpty);
      await tester.tap(find.byKey(installRetryKey));
      await tester.pumpAndSettle();
      expect(picker.picks, 1);
      expect(bundlePicker.picks, 2);
      expect(rig.filePairs.single, (manifest, bundle));
      expect(find.byKey(installRetryKey), findsNothing);
      expect(picker.discarded, [manifest]);
    });

    testWidgets('a bundle that does not match is damaged, with no Retry', (
      tester,
    ) async {
      final rig = ManifestRig()
        ..outcome = manifestInvalid(PackageErrorCode.packageHashMismatch);
      await pumpManifestControls(
        tester,
        manifestEntry(rig),
        picker: FakeManifestPicker([missingFile('manifest.json')]),
        bundlePicker: FakeManifestPicker([existingFile('other.js')]),
      );
      await installFromManifestFilePick(tester);
      expect(
        manifestErrorText(tester),
        'This plugin is damaged or has been tampered with',
      );
      expect(find.byKey(installRetryKey), findsNothing);
    });

    testWidgets('a bundle on another host is shown plainly, with no Retry', (
      tester,
    ) async {
      final rig = ManifestRig()
        ..outcome = manifestInvalid(PackageErrorCode.packageBundleOtherHost);
      await pumpManifestControls(tester, manifestEntry(rig));
      await installFromManifestLink(tester);
      expect(
        manifestErrorText(tester),
        'The plugin file must be hosted next to its manifest',
      );
      expect(find.byKey(installRetryKey), findsNothing);
    });

    testWidgets('offline on a manifest link offers Retry, which asks again', (
      tester,
    ) async {
      final rig = ManifestRig()
        ..outcome = const PackageDownloadRefused(
          PackageFetchFailure.unavailable,
        );
      await pumpManifestControls(tester, manifestEntry(rig));
      await installFromManifestLink(tester);
      expect(
        manifestErrorText(tester),
        PackageFetchFailure.unavailable.userMessage,
      );
      rig.outcome = null;
      await tester.tap(find.byKey(installRetryKey));
      await tester.pumpAndSettle();
      expect(rig.manifestLinks, hasLength(2));
    });

    testWidgets('without a file source nothing is read', (tester) async {
      final rig = ManifestRig();
      await pumpManifestControls(
        tester,
        manifestEntry(rig, withFileSource: false),
        picker: FakeManifestPicker([missingFile('manifest.json')]),
        bundlePicker: FakeManifestPicker([existingFile('plugin.js')]),
      );
      await installFromManifestFilePick(tester);
      expect(manifestErrorText(tester), manifestFileNotReadyMessage);
      expect(rig.installed, isEmpty);
    });
  });

  group('store builds', () {
    test('a manifest file is refused and no source is built', () async {
      final rig = ManifestRig();
      final result = await manifestEntry(rig, storeSafe: true)
          .installFromManifestFile(
            missingFile('manifest.json'),
            existingFile('plugin.js'),
          );
      expect(result.message, fileInstallUnavailableMessage);
      expect(rig.filePairs, isEmpty);
      expect(rig.installed, isEmpty);
    });

    test('there is no manifest file source when the build is store-safe', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        container.read(pluginManifestFileSourceFactoryProvider),
        forcedSafe ? isNull : isNotNull,
      );
    });
  });

  group('accessibility', skip: forcedSafe, () {
    final states = <(String, String, bool)>[
      ('bundle missing', bundleMissingMessage, true),
      ('hash mismatch', damagedPackageMessage, false),
      ('other host', bundleOtherHostMessage, false),
      ('offline', PackageFetchFailure.unavailable.userMessage, true),
    ];
    for (final (name, message, retry) in states) {
      testWidgets('$name: label, focus and targets', (tester) async {
        final handle = tester.ensureSemantics();
        final rig = ManifestRig()..outcome = manifestOutcomeFor(message);
        await pumpManifestControls(tester, manifestEntry(rig));
        await installFromManifestLink(tester);
        expect(
          tester.getSemantics(find.byKey(installResultKey)).label,
          '$manifestInstallFailedLabel. $message',
        );
        expect(
          tester.binding.focusManager.primaryFocus?.debugLabel,
          'install result',
        );
        expect(
          find.byKey(installRetryKey),
          retry ? findsOneWidget : findsNothing,
        );
        if (retry) {
          final size = tester.getSize(find.byKey(installRetryKey));
          expect(size.width, greaterThanOrEqualTo(44));
          expect(size.height, greaterThanOrEqualTo(44));
          expect(
            tester.getSemantics(find.byKey(installRetryKey)).label,
            'Retry',
          );
        }
        handle.dispose();
      });

      testWidgets('$name: no overflow at 200% text', (tester) async {
        final rig = ManifestRig()..outcome = manifestOutcomeFor(message);
        await pumpManifestControls(tester, manifestEntry(rig), textScale: 2);
        await installFromManifestLink(tester);
        expect(tester.takeException(), isNull);
        if (retry) {
          final size = tester.getSize(find.byKey(installRetryKey));
          expect(size.height, greaterThanOrEqualTo(44));
        }
      });
    }
  });

  group('goldens', skip: forcedSafe, () {
    for (final (themeName, dark) in [('dark', true), ('light', false)]) {
      for (final (state, message) in [
        ('bundle_missing', bundleMissingMessage),
        ('hash_mismatch', damagedPackageMessage),
        ('other_host', bundleOtherHostMessage),
        ('offline', PackageFetchFailure.unavailable.userMessage),
      ]) {
        testWidgets('$state in $themeName theme', tags: ['golden'], (
          tester,
        ) async {
          final rig = ManifestRig()..outcome = manifestOutcomeFor(message);
          await pumpManifestControls(tester, manifestEntry(rig), dark: dark);
          await installFromManifestLink(tester);
          await expectLater(
            find.byKey(const ValueKey('golden-area')),
            matchesGoldenFile('goldens/manifest_file_${state}_$themeName.png'),
          );
        });
      }
    }
  });
}

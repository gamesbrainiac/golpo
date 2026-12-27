/// Choosing a plugin package on an iPhone (task 3.3 of open-store-plugins).
///
/// On iOS an audiobook is linked where it lies (LIB-231). A plugin package is
/// not: the production package picker asks the system for a copy, the host
/// reads that copy as a package file, and the copy is removed afterwards. Runs
/// in both editions (tools/test.sh runs it with the store defines too).
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/platform/documents/ios_document_picker.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:path/path.dart' as p;

import '../../support/shell_harness.dart';
import 'add_plugin_test.dart' show AddHost;

/// The system picker: hands out [file], as the plugin's iOS side does with the
/// copy it made.
final class _SystemPicker extends FilePickerPlatform {
  _SystemPicker(this.file);
  final File file;
  int calls = 0;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Object? Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    calls++;
    // A filter would hide `.golpo` files: iOS knows no such type.
    expect(type, FileType.any);
    expect(allowedExtensions, isNull);
    return [_Picked(file)];
  }
}

final class _Picked extends PlatformFile {
  _Picked(this.file);
  final File file;

  @override
  String get name => p.basename(file.path);
  @override
  Uri get uri => file.uri;
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => file.lengthSync();
  @override
  Future<int?> length() => file.length();
  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();
  @override
  Stream<Uint8List> readAsByteStream() =>
      file.openRead().map(Uint8List.fromList);
}

void main() {
  testWidgets(
    'a chosen .golpo file is read as a package, never linked as a book',
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('golpo-iphone-package-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final copy = File(p.join(dir.path, 'mock-store.golpo'))
        ..writeAsStringSync('the package');

      final before = FilePickerPlatform.instance;
      final system = _SystemPicker(copy);
      FilePickerPlatform.instance = system;
      addTearDown(() => FilePickerPlatform.instance = before);

      // The picker that links audiobooks where they lie.
      final linked = <MethodCall>[];
      const channel = MethodChannel(documentPickerChannelName);
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, (call) async {
          linked.add(call);
          return null;
        });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final sources = <InstallSource>[];
      String? read;
      await pumpGolpoApp(
        tester,
        location: addPluginLocation,
        overrides: [
          pluginHostPortProvider.overrideWithValue(
            AddHost(bundledPlugins: BundledPluginMode.offer),
          ),
          filePickerGatewayProvider.overrideWith(
            (ref) => throw StateError('the audiobook picker was asked'),
          ),
          pluginInstallEntryProvider.overrideWith(
            (ref) => PluginInstallEntry(
              consent: (r) async => ConsentDecision.decline,
              install: (source, consent) async {
                sources.add(source);
                read = await utf8.decodeStream(source.open());
                return const InstallCancelled(
                  InstallCancelReason.declined,
                  InstallStage.consent,
                );
              },
            ),
          ),
        ],
      );
      await tester.ensureVisible(find.byKey(installFileButtonKey));
      await tester.runAsync(() async {
        await tester.tap(find.byKey(installFileButtonKey));
        // The file is gone from the disk before the app hears of it: wait for
        // the result on the screen, or the progress indicator never ends.
        bool open() =>
            copy.existsSync() ||
            find.byKey(installResultKey).evaluate().isEmpty;
        for (var i = 0; i < 500 && open(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(system.calls, 1);
      expect(sources.single, isA<PackageFileSource>());
      expect(sources.single.kind, InstallSourceKind.file);
      expect(read, 'the package');
      expect(linked, isEmpty);
      expect(copy.existsSync(), isFalse, reason: 'the copy is removed');
      expect(find.byKey(installResultKey), findsOneWidget);
    },
  );
}

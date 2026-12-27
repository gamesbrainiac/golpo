// Linking on iOS (LIB-230, add-library design L11): the Dart side against a
// fake channel, the switch, the words, and what the Swift files must keep to.
// The Swift rules themselves run in `make test-ios-rules`; the way through the
// whole app is integration_test/ios_link_test.dart.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/import_widgets.dart';
import 'package:golpo/features/library/linked_file_picker.dart';
import 'package:golpo/platform/documents/ios_document_picker.dart';
import 'package:golpo/platform/documents/ios_linking.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:material_ui/material_ui.dart';

const _a = 'bookmark:0f8fad5b-d9cb-469f-a165-70867728950e';
const _b = 'bookmark:7c9e6679-7425-40de-944b-e07fc1f90ae7';
const _pickerChannel = MethodChannel(documentPickerChannelName);
const _documentsChannel = MethodChannel(documentsChannelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  Object? Function(MethodCall call)? answer;

  setUp(() {
    calls.clear();
    answer = null;
    for (final channel in [_pickerChannel, _documentsChannel]) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return answer?.call(call);
      });
    }
  });
  tearDown(() {
    for (final channel in [_pickerChannel, _documentsChannel]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  /// The Swift side saying the picker has closed with a choice.
  Future<void> picked() => messenger.handlePlatformMessage(
    documentPickerChannelName,
    const StandardMethodCodec().encodeMethodCall(const MethodCall('picked')),
    (_) {},
  );

  PluginFilePickerGateway gateway(DocumentAccess access) =>
      PluginFilePickerGateway(
        platform: PickerPlatform.ios,
        documentAccess: access,
        iosPicker: IosDocumentPicker(),
      );

  group('the picker channel', () {
    test('files come back with address, name and size', () async {
      answer = (_) => [
        {'uri': _a, 'displayName': 'Dune.m4b', 'size': 7},
        {'displayName': 'Lost.mp3', 'error': 'revoked'},
      ];
      final files = (await IosDocumentPicker().pickFiles())!;
      expect(calls, ['pickFiles']);
      expect(files.map((f) => (f.uri, f.displayName, f.sizeBytes)), [
        (_a, 'Dune.m4b', 7),
        (null, 'Lost.mp3', null),
      ]);
    });

    test('a cancelled picker is null and reports no choice', () async {
      var told = 0;
      final picker = IosDocumentPicker();
      expect(await picker.pickFiles(onPicked: () => told++), isNull);
      expect(await picker.pickFolder(onPicked: () => told++), isNull);
      expect(told, 0);
    });

    test('the choice is reported before the bookmarks are made', () async {
      final order = <String>[];
      messenger.setMockMethodCallHandler(_pickerChannel, (call) async {
        await picked();
        order.add('answered');
        return [
          {'uri': _a, 'displayName': 'Dune'},
        ];
      });
      final folder = await IosDocumentPicker().pickFolder(
        onPicked: () => order.add('picked'),
      );
      expect(order, ['picked', 'answered']);
      expect(folder!.uri, _a);
    });
  });

  group('the gateway', () {
    test('links the files and names those whose access was lost', () async {
      answer = (_) => [
        {'uri': _a, 'displayName': 'Dune.m4b', 'size': 7},
        {'displayName': 'Lost.mp3', 'error': 'revoked'},
        {'uri': _b, 'displayName': 'Gone.mp3', 'size': 1},
      ];
      final files = (await gateway(FakeDocumentAccess()..seedGrant(_a))
          .pickFiles())!;
      expect(files.paths, isEmpty, reason: 'nothing was copied');
      final source = files.linked.single;
      expect(source.documentUri, _a);
      expect(source.grantUri, _a);
      expect(source.sizeBytes, 7);
      expect(files.lostAccess, ['Lost.mp3', 'Gone.mp3']);
    });

    test('a folder is its address, or an error that says why', () async {
      answer = (_) => [
        {'uri': _a, 'displayName': 'Dune'},
      ];
      final ios = gateway(FakeDocumentAccess());
      expect(ios.canPickFolder, isTrue);
      expect(await ios.pickFolder(), _a);
      expect(await GatewayLinkedFilePicker(ios).pickTree(), _a);
      answer = (_) => [
        {'displayName': 'Dune', 'error': 'revoked'},
      ];
      await expectLater(
        ios.pickFolder(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Golpo could not keep access to the folder.',
          ),
        ),
      );
    });
  });

  test('a file that is only in iCloud is told apart from the others', () async {
    answer = (_) => throw PlatformException(code: 'notDownloaded');
    await expectLater(
      MethodChannelDocumentAccess().open(_a),
      throwsA(
        isA<DocumentException>().having(
          (e) => e.kind,
          'kind',
          DocumentErrorKind.notDownloaded,
        ),
      ),
    );
  });

  test('linking on iOS is switched on; without the linking picker files are '
      'still copied and no folder is offered', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(iosLinkingEnabledProvider), isTrue);
    expect(
      PluginFilePickerGateway(platform: PickerPlatform.ios).canPickFolder,
      isFalse,
    );
  });

  test('"Find the file" of a copied book gets copies, not links', () {
    final linking = gateway(FakeDocumentAccess());
    final container = ProviderContainer(
      overrides: [filePickerGatewayProvider.overrideWithValue(linking)],
    );
    addTearDown(container.dispose);
    final copying = container.read(copyingFilePickerGatewayProvider);
    expect(copying, isA<PluginFilePickerGateway>());
    expect(copying.canPickFolder, isFalse);
    expect((copying as PluginFilePickerGateway).iosPicker, isNull);
    expect(copying.documentAccess, isNull);
  });

  test('stat says when a file is only in iCloud', () async {
    answer = (_) => [
      {'uri': _a, 'displayName': 'a.mp3', 'size': 5, 'downloaded': false},
      {'uri': _b, 'displayName': 'b.mp3', 'size': 5},
    ];
    final stats = await MethodChannelDocumentAccess().stat([_a, _b]);
    expect([for (final s in stats) s.isOk], [true, true]);
    expect([for (final s in stats) s.isReadable], [false, true]);
  });

  testWidgets('the choice speaks of Files and iCloud Drive on an iPhone only, '
      'fits large text and has labelled targets of 48 points', (tester) async {
    Future<void> show(TargetPlatform platform) => tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: const Scaffold(body: ImportChooser()),
      ),
    );

    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    await show(TargetPlatform.iOS);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'From the Files app or iCloud Drive. Each file becomes its own book.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'From the Files app or iCloud Drive. '
        'A folder of audio files becomes one book.',
      ),
      findsOneWidget,
    );
    for (final (key, label) in [
      (importChooseFilesKey, 'Add audio files'),
      (importChooseFolderKey, 'Add a folder as one book'),
    ]) {
      expect(tester.getSize(find.byKey(key)).height, greaterThanOrEqualTo(48));
      expect(find.bySemanticsLabel(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();

    await show(TargetPlatform.android);
    await tester.pumpAndSettle();
    expect(find.text('Each file becomes its own book.'), findsOneWidget);
    expect(find.textContaining('iCloud'), findsNothing);
  });

  group('the Swift side', () {
    String read(String path) => File(path).readAsStringSync();
    final sources = {
      for (final f in Directory('ios/Runner/Documents').listSync())
        f.path.split('/').last: read(f.path),
    };

    test('every file is in the Runner target and registered', () {
      final project = read('ios/Runner.xcodeproj/project.pbxproj');
      expect(sources, hasLength(5));
      for (final name in sources.keys) {
        expect(
          '$name in Sources'.allMatches(project),
          hasLength(2),
          reason: name,
        );
      }
      expect(
        read('ios/Runner/AppDelegate.swift'),
        contains('DocumentsChannel.register(messenger:'),
      );
    });

    test('answers on the channels Dart calls', () {
      expect(
        sources['DocumentsChannel.swift'],
        contains('"$documentsChannelName"'),
      );
      expect(
        sources['DocumentPicker.swift'],
        contains('"$documentPickerChannelName"'),
      );
    });

    test('opens the picker in open mode and never copies', () {
      final picker = sources['DocumentPicker.swift']!;
      expect(picker, contains('asCopy: false'));
      expect(picker, isNot(contains('asCopy: true')));
      for (final MapEntry(:key, :value) in sources.entries) {
        expect(value, isNot(contains('.copyItem')));
        expect(value, isNot(contains('.moveItem')));
        // Only the store deletes, and only its own entries.
        if (key != 'BookmarkStore.swift') {
          expect(value, isNot(contains('.removeItem')), reason: key);
        }
      }
    });

    test('has the way in for tests in debug builds only', () {
      final picker = sources['DocumentPicker.swift']!;
      final start = picker.indexOf('#if DEBUG');
      final use = picker.indexOf('case "linkForTest"');
      expect(use, greaterThan(start));
      expect(picker.indexOf('#endif'), greaterThan(use));
      expect('"linkForTest"'.allMatches(picker), hasLength(1));
    });

    test('logs nothing and passes on no system error text', () {
      for (final MapEntry(:key, :value) in sources.entries) {
        for (final call in [
          'print(',
          'NSLog',
          'os_log',
          'Logger',
          'localizedDescription',
        ]) {
          expect(value, isNot(contains(call)), reason: key);
        }
      }
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/file_picker_gateway.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/linked_file_picker.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

const _tree =
    'content://com.android.externalstorage.documents/tree/primary%3AAudio%2FDune';

class _Gateway implements FilePickerGateway {
  _Gateway({this.files, this.folder});

  PickedFiles? files;
  String? folder;
  int released = 0;

  @override
  bool get canPickFolder => true;

  @override
  Future<PickedFiles?> pickFiles({void Function()? onPicked}) async => files;

  @override
  Future<String?> pickFolder({void Function()? onPicked}) async => folder;
}

PickedFiles _linked(List<String> uris, {List<String> lost = const []}) =>
    PickedFiles.linked([
      for (final u in uris)
        LinkedSource(
          documentUri: u,
          displayName: u.split('/').last,
          grantUri: u,
          sizeBytes: 10,
        ),
    ], lostAccess: lost);

void main() {
  group('the folder choice by platform', () {
    test('Android offers Folder when documents can be linked', () {
      final gateway = PluginFilePickerGateway(
        documentAccess: FakeDocumentAccess(),
        platform: PickerPlatform.android,
      );
      expect(gateway.canPickFolder, isTrue);
    });

    test('desktop offers Folder, iOS keeps Files only', () {
      expect(
        PluginFilePickerGateway(platform: PickerPlatform.desktop).canPickFolder,
        isTrue,
      );
      expect(
        PluginFilePickerGateway(platform: PickerPlatform.ios).canPickFolder,
        isFalse,
      );
    });
  });

  group('picking a folder on Android', () {
    late FakeDocumentAccess access;
    Uri? answer;
    bool? askedForGrant;

    PluginFilePickerGateway gateway() => PluginFilePickerGateway(
      documentAccess: access,
      platform: PickerPlatform.android,
      pickTree: (android) async {
        askedForGrant = android;
        return answer;
      },
    );

    setUp(() {
      access = FakeDocumentAccess()..addTree(_tree);
      answer = Uri.parse(_tree);
      askedForGrant = null;
    });

    test('returns the tree URI once its grant is persisted', () async {
      access.seedGrant(_tree);
      expect(await gateway().pickFolder(), _tree);
      expect(askedForGrant, isTrue);
    });

    test('asks for the grant again when the system does not hold it', () async {
      expect(await gateway().pickFolder(), _tree);
      expect({for (final g in await access.persistedGrants()) g.uri}, {_tree});
    });

    test('says so when the grant cannot be kept', () async {
      access = FakeDocumentAccess();
      await expectLater(gateway().pickFolder(), throwsStateError);
    });

    test('a dismissed picker is null', () async {
      answer = null;
      expect(await gateway().pickFolder(), isNull);
    });
  });

  test('a tree URI is named after its folder', () {
    expect(treeDisplayName(_tree), 'Dune');
    expect(
      treeDisplayName(
        'content://com.android.externalstorage.documents/tree/primary%3A',
      ),
      'primary',
    );
  });

  group('the linking picker on the gateway ("Find the file")', () {
    test('picks documents to link and returns their URIs', () async {
      final picker = GatewayLinkedFilePicker(
        _Gateway(files: _linked(['content://docs/a.m4b'])),
      );
      expect(await picker.pickDocuments(), ['content://docs/a.m4b']);
    });

    test('a cancelled pick is null', () async {
      final picker = GatewayLinkedFilePicker(_Gateway());
      expect(await picker.pickDocuments(), isNull);
      expect(await picker.pickTree(), isNull);
    });

    test('a pick whose grant was lost fails instead of changing things', () {
      final picker = GatewayLinkedFilePicker(
        _Gateway(files: _linked(const [], lost: ['a.m4b'])),
      );
      expect(picker.pickDocuments(), throwsStateError);
    });

    test('the folder book picks the folder again', () async {
      final picker = GatewayLinkedFilePicker(_Gateway(folder: _tree));
      expect(await picker.pickTree(), _tree);
    });
  });
}

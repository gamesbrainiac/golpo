import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

const _tree = 'content://tree/primary%3AAudiobooks';

void main() {
  late FakeDocumentAccess access;
  late DocumentTreeWatchedFolder folder;

  setUp(() {
    access = FakeDocumentAccess()
      ..addTree(_tree)
      ..seedGrant(_tree);
    folder = DocumentTreeWatchedFolder(access, _tree);
  });

  test('lists files of the folder with size and modified time', () async {
    access
      ..addDocument(
        '$_tree/story',
        displayName: 'story.mp3',
        sizeBytes: 42,
        lastModifiedMs: 7,
        parentTree: _tree,
      )
      ..addDocument(
        '$_tree/deep',
        displayName: 'deep.mp3',
        parentTree: _tree,
        relativePath: 'sub/deep.mp3',
      );
    final files = await folder.list();
    expect(files, hasLength(1));
    expect(files.single.name, 'story.mp3');
    expect(files.single.sizeBytes, 42);
    expect(files.single.modifiedAtMs, 7);
  });

  test(
    'folders nested two or more levels deep do not fail the listing',
    () async {
      access
        ..addDocument(
          '$_tree/story',
          displayName: 'story.mp3',
          parentTree: _tree,
        )
        ..addDocument(
          '$_tree/deep',
          displayName: 'deep.mp3',
          parentTree: _tree,
          relativePath: 'a/b/deep.mp3',
        )
        ..addDocument(
          '$_tree/deeper',
          displayName: 'deeper.mp3',
          parentTree: _tree,
          relativePath: 'a/b/c/d/deeper.mp3',
        );
      final files = await folder.list();
      expect(files.map((f) => f.name), ['story.mp3']);
    },
  );

  test('imports a copy and keeps the tree grant', () async {
    access.addDocument(
      '$_tree/story',
      displayName: 'story.mp3',
      sizeBytes: 42,
      parentTree: _tree,
    );
    final file = (await folder.list()).single;
    final request = folder.requestFor(file);
    expect(request.linkedSources.single.copyOnce, isTrue);
    expect(request.linkedSources.single.grantUri, _tree);
    expect(await folder.removeSource(file), isFalse);
  });

  test('revoked access and a missing folder are reported by kind', () async {
    access.revoke(_tree);
    await expectLater(
      folder.list(),
      throwsA(
        isA<WatchedFolderException>().having(
          (e) => e.kind,
          'kind',
          WatchedFolderErrorKind.accessRevoked,
        ),
      ),
    );
    final other = DocumentTreeWatchedFolder(access, 'content://tree/none');
    access.seedGrant('content://tree/none');
    await expectLater(
      other.list(),
      throwsA(
        isA<WatchedFolderException>().having(
          (e) => e.kind,
          'kind',
          WatchedFolderErrorKind.gone,
        ),
      ),
    );
  });
}

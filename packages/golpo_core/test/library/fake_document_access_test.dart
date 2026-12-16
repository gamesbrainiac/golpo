import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:test/test.dart';

void main() {
  test(
    'oldest grant is evicted past the limit and stat reports revoked',
    () async {
      final fake = FakeDocumentAccess(grantLimit: 2);
      for (final n in ['a', 'b', 'c']) {
        fake.addDocument('u$n', displayName: '$n.mp3', sizeBytes: 1);
        await fake.takeGrant('u$n');
      }
      expect((await fake.persistedGrants()).map((g) => g.uri), ['ub', 'uc']);
      final stats = await fake.stat(['ua', 'ub']);
      expect(stats[0].error, DocumentErrorKind.revoked);
      expect(stats[1].isOk, isTrue);
    },
  );

  test('notFound, notSeekable and handles', () async {
    final fake = FakeDocumentAccess();
    fake.addDocument('u', displayName: 'a.mp3', sizeBytes: 9);
    fake.addDocument('v', displayName: 'v.mp3', seekable: false);
    await fake.takeGrant('u');
    await fake.takeGrant('v');
    final opened = await fake.open('u');
    expect(opened.sizeBytes, 9);
    expect(fake.openHandles, {opened.handle});
    await fake.close(opened.handle);
    expect(fake.openHandles, isEmpty);
    await expectLater(
      fake.open('v'),
      throwsA(
        isA<DocumentException>().having(
          (e) => e.kind,
          'kind',
          DocumentErrorKind.notSeekable,
        ),
      ),
    );
    fake.removeDocument('u');
    expect((await fake.stat(['u'])).single.error, DocumentErrorKind.notFound);
  });

  test('listTree returns children of the tree grant', () async {
    final fake = FakeDocumentAccess()..addTree('t');
    fake.addDocument(
      't/1',
      displayName: '1.mp3',
      parentTree: 't',
      relativePath: 'D/1.mp3',
    );
    fake.seedGrant('t');
    final out = await fake.listTree('t');
    expect(out.single.relativePath, 'D/1.mp3');
    fake.revoke('t');
    await expectLater(fake.listTree('t'), throwsA(isA<DocumentException>()));
  });
}

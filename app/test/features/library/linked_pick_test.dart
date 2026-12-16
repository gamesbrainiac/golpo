import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/linked_pick.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';

LinkedSource _source(String name) => LinkedSource(
  documentUri: 'content://docs/$name',
  displayName: name,
  grantUri: 'content://docs/$name',
);

void main() {
  test('a picked document with a persisted grant is kept as it is', () async {
    final access = FakeDocumentAccess()
      ..addDocument('content://docs/a.mp3', displayName: 'a.mp3')
      ..seedGrant('content://docs/a.mp3');
    final result = await secureGrants([_source('a.mp3')], access);
    expect(result.kept.map((s) => s.displayName), ['a.mp3']);
    expect(result.lost, isEmpty);
  });

  test('a document without a grant is taken again', () async {
    final access = FakeDocumentAccess()
      ..addDocument('content://docs/a.mp3', displayName: 'a.mp3');
    final result = await secureGrants([_source('a.mp3')], access);
    expect(result.kept, hasLength(1));
    expect(
      (await access.persistedGrants()).map((g) => g.uri),
      contains('content://docs/a.mp3'),
    );
  });

  test('a document whose grant cannot be kept is left out', () async {
    final access = FakeDocumentAccess()
      ..addDocument('content://docs/a.mp3', displayName: 'a.mp3')
      ..seedGrant('content://docs/a.mp3');
    // No such document: takeGrant throws.
    final result = await secureGrants([
      _source('a.mp3'),
      _source('gone.mp3'),
    ], access);
    expect(result.kept.map((s) => s.displayName), ['a.mp3']);
    expect(result.lost, ['gone.mp3']);
  });
}

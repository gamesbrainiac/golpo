import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo_core/golpo_core.dart';

import '../../support/import_harness.dart';

void main() {
  const reader = IsolateMetadataReader(TagMetadataReader());

  test('reads tags in an isolate and returns the same metadata', () async {
    final path = fixturePath('tagged.mp3');
    final inIsolate = await reader.read(path);
    final direct = await const TagMetadataReader().read(path);
    expect(inIsolate.title, direct.title);
    expect(inIsolate.duration, direct.duration);
  });

  test('a corrupt file still throws the typed exception', () async {
    await expectLater(
      reader.read(fixturePath('corrupt.mp3')),
      throwsA(isA<MetadataReadException>()),
    );
  });
}

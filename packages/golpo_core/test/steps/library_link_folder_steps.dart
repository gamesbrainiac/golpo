/// Real step definitions for linking a folder in place (LIB-224, add-library
/// design L1, L4, L8): one tree grant covers every part, the parts are
/// document URIs below it, nothing is copied.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../bdd/runner.dart' show findRepoRoot;
import 'library_link_import_steps.dart';
import 'registry.dart';

const _treeUri =
    'content://com.android.externalstorage.documents/tree/primary%3AMyBook';

String _childUri(String relative) =>
    'content://com.android.externalstorage.documents/tree/primary%3AMyBook/'
    'document/primary%3AMyBook%2F${Uri.encodeComponent(relative)}';

/// Registers the linked-folder steps.
void registerLibraryLinkFolderSteps(StepRegistry registry) {
  registry
    ..define(
      RegExp(
        r'^the folder picker returns a linked folder with the '
        r'files (.+)$',
      ),
      (ctx, args) {
        final w = LinkWorld.of(ctx);
        final names = RegExp(r'"([^"]+)"')
            .allMatches(args[0]! as String)
            .map((m) => m.group(1)!)
            .toList();
        final bytes = File(
          '${findRepoRoot().path}/packages/golpo_core/test/fixtures/audio/'
          'tagged.mp3',
        ).readAsBytesSync();
        w.access
          ..addTree(_treeUri)
          ..seedGrant(_treeUri);
        for (final name in names) {
          final uri = _childUri(name);
          w.access.addDocument(
            uri,
            displayName: name,
            sizeBytes: bytes.length,
            parentTree: _treeUri,
          );
          w.reader.bytes[uri] = Uint8List.fromList(bytes);
          w.reader.metadata[uri] = AudioMetadata(
            format: AudioFormat.mp3,
            duration: const Duration(minutes: 1),
          );
        }
      },
    )
    ..define('the linked folder is imported', (ctx, args) async {
      final w = LinkWorld.of(ctx);
      final importer = FolderImporter(
        pipeline: w.pipeline(),
        repository: w.import.library.repo,
        documentAccess: w.access,
      );
      ctx['folderResult'] = await importer.importLinkedFolder(
        _treeUri,
        displayName: 'MyBook',
      );
      expect(w.access.openHandles, isEmpty, reason: 'every handle is closed');
    })
    ..define('the book has {int} parts read from the linked folder', (
      ctx,
      args,
    ) async {
      final w = LinkWorld.of(ctx);
      final result = ctx['folderResult']! as FolderImportResult;
      expect(result.summary.imported, hasLength(1));
      final details = await w.book('MyBook');
      expect(details.book.isLinked, isTrue);
      expect(details.files, hasLength(args[0]! as int));
      for (final f in details.files) {
        expect(f.link?.grantUri, _treeUri);
        expect(f.link?.documentUri, _childUri(f.relativePath));
        expect(f.link?.displayName, f.relativePath);
      }
      expect(await w.import.library.repo.referencedGrantUris(), {_treeUri});
    })
    ..define('Golpo holds {int} access grant for the folder', (
      ctx,
      args,
    ) async {
      final w = LinkWorld.of(ctx);
      expect(await w.grants(), {_treeUri});
      expect(args[0], 1);
    });
}

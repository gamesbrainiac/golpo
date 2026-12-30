/// Steps of `features/book-details` (complete-book-details task 2.3).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'library_import_pipeline_steps.dart';
import 'registry.dart';

/// Registers the steps for the details of a book.
void registerBookDetailsSteps(StepRegistry registry) {
  registry.define(
    'a file whose tags name a narrator and a series is imported',
    (ctx, args) async {
      final w = ImportWorld.of(ctx);
      final source = w.diskSource('Tagged.mp3');
      w.metadata['Tagged.mp3'] = AudioMetadata(
        format: AudioFormat.mp3,
        duration: const Duration(seconds: 1),
        title: 'Tagged',
        narrator: 'Ann Reader',
        series: 'Saga',
        seriesNumber: '2',
      );
      await w.importBook([source]);
    },
  );

  registry.define('the details of the book show both and name the file as '
      'their source', (ctx, args) async {
    final w = ImportWorld.of(ctx);
    final book = (w.lastOutcome as ImportSucceeded).book;
    final metadata = await w.library.repo.getMetadata(book.id);
    expect(metadata, isNotNull);
    expect(metadata!.narrators.value, ['Ann Reader']);
    expect(metadata.narrators.source, const DetailSource.file());
    expect(metadata.series.value, const BookSeries('Saga', '2'));
    expect(metadata.series.source, const DetailSource.file());
  });
}

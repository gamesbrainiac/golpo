/// The `dart:io` and `dart:isolate` side of the import pipeline.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. The app wires `ImportPipeline` with
/// [IoImportFileSystem] and [IsolateCopyEngine].
library;

export 'library/import/io/io_import_file_system.dart';
export 'library/import/io/io_zip_inflater.dart';
export 'library/import/io/isolate_copy_engine.dart';
export 'library/linked/io/descriptor_file.dart';
export 'library/linked/io/fd_linked_document_reader.dart';
export 'library/linked/io/fd_reader.dart';
export 'library/watch/io/directory_watched_folder.dart';
export 'src/companion/ingest/io/isolate_text_ingest_worker.dart';
export 'src/companion/listening/io/isolate_listening_search.dart';
export 'src/companion/map/io/io_heard_word_files.dart';
export 'src/companion/map/io/isolate_map_maker.dart';

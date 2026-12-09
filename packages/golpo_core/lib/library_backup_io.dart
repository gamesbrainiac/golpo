/// The `dart:io` side of the backup export: zlib for the zip writer.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. The app passes [createIoZipDeflater] as the
/// `BackupExporter.deflater`.
library;

export 'library/backup/io/io_zip_deflater.dart';

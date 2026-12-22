/// The converters registered by sniffed format (add-companion-texts task
/// 2.10; design D2, D5, D7).
library;

import '../../../library/import/import_file_system.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import '../epub/epub_content_converter.dart' show epubConverterVersion;
import '../epub/epub_text_converter.dart';
import '../mobi/mobi6_converter.dart' show mobiConverterVersion;
import '../mobi/mobi_text_converter.dart';
import '../txt/txt_convert.dart' show txtConverterVersion;
import '../txt/txt_converter.dart';
import 'sniff.dart' show TextRefusal;
import 'text_converter.dart';

/// The converter version the current build writes for [format]; a cache
/// with another version is rebuilt from the stored original.
int currentConverterVersion(TextFormat format) => switch (format) {
  TextFormat.epub => epubConverterVersion,
  TextFormat.mobi => mobiConverterVersion,
  TextFormat.txt => txtConverterVersion,
};

/// A [TextConverter] that hands each request to the converter registered for
/// its detected format. A format with none is refused as unsupported.
final class TextConverterRegistry implements TextConverter {
  /// A registry of [converters].
  const TextConverterRegistry(this.converters);

  /// EPUB, MOBI (including KF8) and TXT: the production set.
  const TextConverterRegistry.production()
    : converters = const {
        TextFormat.epub: EpubTextConverter(),
        TextFormat.mobi: MobiTextConverter(),
        TextFormat.txt: TxtTextConverter(),
      };

  final Map<TextFormat, TextConverter> converters;

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) {
    final converter = converters[request.format];
    if (converter == null) {
      return Future.value(
        TextConversionRefused(
          TextRefusal.unknown,
          'no converter for ${request.format.wireName}',
        ),
      );
    }
    return converter.convert(
      request,
      fileSystem: fileSystem,
      isCancelled: isCancelled,
      onProgress: onProgress,
    );
  }
}

/// The production converter, as a [TextConverterFactory] for the worker
/// isolate.
TextConverter productionTextConverter() =>
    const TextConverterRegistry.production();

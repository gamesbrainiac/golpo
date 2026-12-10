import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:golpo_core/golpo_core.dart' show GolpoColors;
import 'package:path/path.dart' as p;

/// The default Golpo artwork for the media controls of books without a
/// cover: the Golpo "G" in the accent colour on the surface colour.
///
/// The media session needs a file (audio_service reads `file:` artwork
/// directly; Flutter assets are not files on Android), so the image is
/// drawn once and written under the app support directory. The file name
/// carries a version; bump it when the drawing changes.
const String defaultArtworkFileName = 'default_artwork_v1.png';

/// Side of the square artwork, in pixels: what Android's media notification
/// and the iOS lock screen show without scaling up.
const int defaultArtworkSize = 512;

/// Returns the default artwork file under [supportDir], drawing it first
/// when it does not exist yet.
Future<File> ensureDefaultArtwork(Directory supportDir) async {
  final file = File(p.join(supportDir.path, 'media', defaultArtworkFileName));
  if (file.existsSync()) return file;
  final bytes = await renderDefaultArtwork();
  await file.parent.create(recursive: true);
  final partial = File('${file.path}.part');
  await partial.writeAsBytes(bytes, flush: true);
  await partial.rename(file.path);
  return file;
}

/// Draws the default artwork as PNG bytes.
Future<Uint8List> renderDefaultArtwork({int size = defaultArtworkSize}) async {
  final recorder = ui.PictureRecorder();
  final side = size.toDouble();
  final canvas = ui.Canvas(recorder)
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, side, side),
      ui.Paint()..color = const ui.Color(GolpoColors.surface),
    );
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: ui.TextAlign.center,
            fontFamily: 'Sora',
            fontSize: side * 0.55,
            fontWeight: ui.FontWeight.w600,
          ),
        )
        ..pushStyle(ui.TextStyle(color: const ui.Color(GolpoColors.accent)))
        ..addText('G');
  final paragraph = builder.build()
    ..layout(ui.ParagraphConstraints(width: side));
  canvas.drawParagraph(paragraph, ui.Offset(0, (side - paragraph.height) / 2));
  final image = await recorder.endRecording().toImage(size, size);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

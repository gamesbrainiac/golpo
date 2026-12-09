import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:golpo_core/golpo_core.dart';

// Cover tints from the approved mockups. The typographic fallback cover picks
// one of these from the book title, so the same title always gets the same
// colour.
const Color coverTintBlue = Color(0xFF2F4B7C);
const Color coverTintTeal = Color(0xFF2E6B5E);
const Color coverTintMaroon = Color(0xFF7A3E48);
const Color coverTintViolet = Color(0xFF5B4B8A);
const Color coverTintBrown = Color(0xFF8A5A2B);

/// The fallback tints, in the order the title hash indexes them.
const List<Color> coverTints = [
  coverTintBlue,
  coverTintTeal,
  coverTintMaroon,
  coverTintViolet,
  coverTintBrown,
];

/// Picks the fallback tint for [title].
///
/// Uses FNV-1a rather than [String.hashCode], which is not guaranteed to be
/// the same from one run to the next.
Color coverTintFor(String title) {
  var hash = 0x811C9DC5;
  for (final unit in title.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return coverTints[hash % coverTints.length];
}

/// A 52-pixel book cover: the cover image when [imageBytes] is given,
/// otherwise a typographic tile with the title on a tint chosen from it.
///
/// The fallback text is decorative and is excluded from semantics; the row
/// that shows the cover announces the title.
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.title,
    this.imageBytes,
    this.size = 52,
  });

  final String title;
  final Uint8List? imageBytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bytes = imageBytes;
    final cover = bytes != null
        ? Image.memory(
            bytes,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          )
        : _fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(GolpoRadii.sm),
      child: SizedBox(width: size, height: size, child: cover),
    );
  }

  Widget _fallback() {
    return ExcludeSemantics(
      child: DecoratedBox(
        key: const ValueKey('book-cover-fallback'),
        decoration: BoxDecoration(color: coverTintFor(title)),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: GolpoFonts.display,
                fontSize: 8,
                fontWeight: FontWeight.w700,
                height: 1.1,
                color: Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

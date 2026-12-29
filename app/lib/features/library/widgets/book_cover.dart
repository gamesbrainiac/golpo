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
/// otherwise a typographic tile with the title initials on a tint chosen from the title.
///
/// The fallback text is decorative and is excluded from semantics; the row
/// that shows the cover announces the title.
class BookCover extends StatelessWidget {
  const BookCover({
    super.key,
    required this.title,
    this.imageBytes,
    this.size = 52,
    this.radius = GolpoRadii.sm,
    this.small = false,
  });

  final String title;
  final Uint8List? imageBytes;
  final double size;

  /// The corner radius.
  final double radius;

  /// Whether the image is decoded at about [size] instead of in full, for a
  /// place that shows many of them.
  final bool small;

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
            // Half as much again for a cover that is wider than high.
            cacheWidth: small
                ? (size * MediaQuery.devicePixelRatioOf(context) * 1.5).round()
                : null,
          )
        : _fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: size, height: size, child: cover),
    );
  }

  Widget _fallback() {
    return ExcludeSemantics(
      child: DecoratedBox(
        key: const ValueKey('book-cover-fallback'),
        decoration: BoxDecoration(color: coverTintFor(title)),
        child: Center(
          child: Text(
            coverInitials(title),
            maxLines: 1,
            // Decoration: it grows with the cover, not with the text size
            // (two letters at twice the size do not fit a small cover).
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: GolpoFonts.display,
              fontSize: size * 0.42,
              fontWeight: FontWeight.w700,
              height: 1,
              color: const Color(0xFFFFFFFF),
            ),
          ),
        ),
      ),
    );
  }
}

const Set<String> _insignificantWords = {'a', 'an', 'the', 'of', 'and'};

/// The initials shown on the typographic fallback cover: the first letters of
/// up to two significant words of [title], upper-case. Articles and
/// conjunctions ("the", "of", ...) are skipped unless nothing else is left;
/// a title without letters or digits gives "?".
String coverInitials(String title) {
  final words = title
      .split(RegExp(r'[\s\-_/:;,.]+'))
      .map((w) => w.replaceAll(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), ''))
      .where((w) => w.isNotEmpty)
      .toList();
  final significant = words
      .where((w) => !_insignificantWords.contains(w.toLowerCase()))
      .toList();
  final chosen = (significant.isEmpty ? words : significant).take(2);
  final initials = chosen
      .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
      .join();
  return initials.isEmpty ? '?' : initials;
}

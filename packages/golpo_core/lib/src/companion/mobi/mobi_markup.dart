/// The tolerant tokenizer for MOBI 6 markup (add-companion-texts task 2.8,
/// design D5).
///
/// MOBI 6 text is loose, HTML 3.2-like markup, not XML: unclosed `<p>`,
/// unquoted attribute values, upper-case tags, stray `&` and `<`. This reads
/// it straight from the decompressed text bytes, so every token knows the
/// byte offset it starts at (`filepos` values are byte offsets into these
/// bytes, counted before any decoding). It never throws and never looks
/// back:
/// * a tag is `<` plus a letter (start tag) or `</` plus a letter (end tag);
///   a tag that does not end within [CompanionTextLimits.maxMobiTagBytes]
///   (or before the end of the text) is read as the text `<`;
/// * comments, `<!...>` declarations and `<?...?>` are skipped;
/// * the content of `script`, `style`, `title` and `textarea` is skipped up
///   to its end tag (it would produce nothing anyway);
/// * names are lower-cased; attribute values are decoded in the book's
///   encoding and their references through [decodeXmlEntities] (the shared
///   [CompanionEntityMapping]); at most
///   [CompanionTextLimits.maxEpubXmlAttributes] attributes are kept, the
///   first of each name.
///
/// It builds nothing: the MOBI 6 converter turns tokens into the document
/// tree the shared XHTML converter reads.
library;

import 'dart:typed_data';

import '../epub/xml_reader.dart' show decodeXmlEntities;
import '../ingest/limits.dart';
import 'mobi_header.dart' show MobiTextEncoding;

/// What a [MobiToken] is.
enum MobiTokenKind { start, end, text }

/// One token. The tokenizer reuses the object it is given.
final class MobiToken {
  MobiTokenKind kind = MobiTokenKind.text;

  /// Byte offset of the token's first byte.
  int start = 0;

  /// Byte offset one past the token's last byte.
  int end = 0;

  /// For tags: the lower-cased local name (`pagebreak` for
  /// `<mbp:pagebreak>`).
  String name = '';

  /// For tags: the lower-cased name as written, prefix included.
  String qualifiedName = '';

  /// For start tags: the attributes, lower-cased names, decoded values.
  Map<String, String> attributes = const {};

  /// For start tags written `<x/>`.
  bool selfClosing = false;
}

const _rawText = {'script', 'style', 'title', 'textarea'};

/// Reads tokens from [bytes] between [from] and [to].
final class MobiMarkupTokenizer {
  MobiMarkupTokenizer(this._bytes, this._encoding, {int from = 0, int? to})
    : _pos = from,
      _end = to ?? _bytes.length;

  final Uint8List _bytes;
  final MobiTextEncoding _encoding;
  int _pos;
  final int _end;
  String? _raw;

  /// Tokens returned so far (the step count bounded by
  /// [CompanionTextLimits.maxMobiTokens]).
  int tokens = 0;

  /// The decoded text of the text token [t] (references decoded).
  String text(MobiToken t) => _decode(t.start, t.end);

  String _decode(int start, int end) {
    final s = _encoding.decode(Uint8List.sublistView(_bytes, start, end));
    return s.contains('&') ? decodeXmlEntities(s) : s;
  }

  /// Reads the next token into [t]; false at the end.
  bool next(MobiToken t) {
    while (_pos < _end) {
      if (_raw != null) {
        _skipRaw(_raw!);
        continue;
      }
      if (_bytes[_pos] == 0x3C) {
        final read = _tag(t);
        if (read == true) {
          tokens++;
          return true;
        }
        if (read == false) continue;
        _textToken(t, _pos, _pos + 1);
        tokens++;
        return true;
      }
      _textToken(t, _pos, _pos);
      tokens++;
      return true;
    }
    return false;
  }

  void _textToken(MobiToken t, int start, int searchFrom) {
    var i = searchFrom;
    while (i < _end && _bytes[i] != 0x3C) {
      i++;
    }
    t
      ..kind = MobiTokenKind.text
      ..start = start
      ..end = i
      ..name = ''
      ..qualifiedName = ''
      ..attributes = const {}
      ..selfClosing = false;
    _pos = i;
  }

  static bool _isLetter(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static bool _isNameChar(int c) =>
      _isLetter(c) ||
      (c >= 0x30 && c <= 0x39) ||
      c == 0x3A ||
      c == 0x5F ||
      c == 0x2D ||
      c == 0x2E;

  static bool _isSpace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

  int _indexOf(int byte, int from) {
    for (var i = from; i < _end; i++) {
      if (_bytes[i] == byte) return i;
    }
    return -1;
  }

  String _lowerAscii(int start, int end) {
    final units = Uint8List(end - start);
    for (var i = start; i < end; i++) {
      final c = _bytes[i];
      units[i - start] = c >= 0x41 && c <= 0x5A ? c + 0x20 : c;
    }
    return String.fromCharCodes(units);
  }

  static String _local(String qname) {
    final colon = qname.lastIndexOf(':');
    return colon < 0 ? qname : qname.substring(colon + 1);
  }

  /// At `<`: true when a tag was read into [t], false when something was
  /// skipped, null when the `<` is text.
  bool? _tag(MobiToken t) {
    final at = _pos;
    final i = at + 1;
    if (i >= _end) return null;
    final c = _bytes[i];
    if (c == 0x21 || c == 0x3F) {
      // `<!--`, `<!...>`, `<?...>`.
      if (c == 0x21 &&
          i + 2 < _end &&
          _bytes[i + 1] == 0x2D &&
          _bytes[i + 2] == 0x2D) {
        var j = i + 3;
        while (j + 2 < _end &&
            !(_bytes[j] == 0x2D &&
                _bytes[j + 1] == 0x2D &&
                _bytes[j + 2] == 0x3E)) {
          j++;
        }
        _pos = j + 2 < _end ? j + 3 : _end;
        return false;
      }
      final gt = _indexOf(0x3E, i);
      _pos = gt < 0 ? _end : gt + 1;
      return false;
    }
    final limit = at + CompanionTextLimits.maxMobiTagBytes < _end
        ? at + CompanionTextLimits.maxMobiTagBytes
        : _end;
    if (c == 0x2F) {
      final n = i + 1;
      if (n >= _end || !_isLetter(_bytes[n])) {
        final gt = _indexOf(0x3E, i);
        if (gt < 0) return null;
        _pos = gt + 1;
        return false;
      }
      var e = n;
      while (e < limit && _isNameChar(_bytes[e])) {
        e++;
      }
      var gt = e;
      while (gt < limit && _bytes[gt] != 0x3E) {
        gt++;
      }
      if (gt >= limit) return null;
      final qname = _lowerAscii(n, e);
      t
        ..kind = MobiTokenKind.end
        ..start = at
        ..end = gt + 1
        ..qualifiedName = qname
        ..name = _local(qname)
        ..attributes = const {}
        ..selfClosing = false;
      _pos = gt + 1;
      return true;
    }
    if (!_isLetter(c)) return null;
    var e = i;
    while (e < limit && _isNameChar(_bytes[e])) {
      e++;
    }
    final qname = _lowerAscii(i, e);
    final attrs = <String, String>{};
    var self = false;
    var j = e;
    while (true) {
      while (j < limit && _isSpace(_bytes[j])) {
        j++;
      }
      if (j >= limit) return null;
      final b = _bytes[j];
      if (b == 0x3E) {
        j++;
        break;
      }
      if (b == 0x2F) {
        if (j + 1 < limit && _bytes[j + 1] == 0x3E) {
          self = true;
          j += 2;
          break;
        }
        j++;
        continue;
      }
      // Attribute name.
      final ns = j;
      while (j < limit) {
        final x = _bytes[j];
        if (_isSpace(x) || x == 0x3D || x == 0x3E || x == 0x2F) break;
        j++;
      }
      if (j == ns) {
        j++;
        continue;
      }
      final name = _lowerAscii(ns, j);
      while (j < limit && _isSpace(_bytes[j])) {
        j++;
      }
      var value = '';
      if (j < limit && _bytes[j] == 0x3D) {
        j++;
        while (j < limit && _isSpace(_bytes[j])) {
          j++;
        }
        if (j >= limit) return null;
        final q = _bytes[j];
        if (q == 0x22 || q == 0x27) {
          var k = j + 1;
          while (k < limit && _bytes[k] != q) {
            k++;
          }
          if (k >= limit) return null;
          value = _decode(j + 1, k);
          j = k + 1;
        } else {
          final vs = j;
          while (j < limit && !_isSpace(_bytes[j]) && _bytes[j] != 0x3E) {
            j++;
          }
          var ve = j;
          // `<img recindex=00001/>`: the slash closes the tag.
          if (ve > vs &&
              _bytes[ve - 1] == 0x2F &&
              j < limit &&
              _bytes[j] == 0x3E) {
            ve--;
          }
          value = _decode(vs, ve);
        }
      }
      if (attrs.length < CompanionTextLimits.maxEpubXmlAttributes) {
        attrs.putIfAbsent(name, () => value);
      }
    }
    final local = _local(qname);
    t
      ..kind = MobiTokenKind.start
      ..start = at
      ..end = j
      ..qualifiedName = qname
      ..name = local
      ..attributes = attrs
      ..selfClosing = self;
    _pos = j;
    if (!self && _rawText.contains(local)) _raw = local;
    return true;
  }

  /// Skips raw text up to `</name` (any case), or to the end.
  void _skipRaw(String name) {
    _raw = null;
    var i = _pos;
    final n = name.length;
    while (i < _end) {
      if (_bytes[i] == 0x3C &&
          i + 2 + n <= _end &&
          _bytes[i + 1] == 0x2F &&
          _lowerAscii(i + 2, i + 2 + n) == name) {
        _pos = i;
        return;
      }
      i++;
    }
    _pos = _end;
  }
}

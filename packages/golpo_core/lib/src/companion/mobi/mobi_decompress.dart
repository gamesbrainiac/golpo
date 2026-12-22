/// Text record decompression of the MOBI reader (add-companion-texts task
/// 2.7): trailing entries, PalmDOC (the LZ77 variant) and HUFF/CDIC
/// (Mobipocket's Huffman dictionary). Every routine is pure, bounded and
/// throws only [MobiError].
///
/// The algorithms follow the MobileRead wiki and calibre's
/// `ebooks/mobi/reader` (`decompress_doc`, `HuffReader`); the bounds are
/// this reader's own ([CompanionTextLimits]).
library;

import 'dart:typed_data';

import '../ingest/limits.dart';
import 'mobi_result.dart';

/// The length of [record] once its trailing entries are removed, per the
/// MOBI header's extra-data [flags]: bits 1 to 15 each mark one entry at the
/// end of the record whose size (itself included) is a backward-read
/// variable-length integer in its last bytes; bit 0 marks the multibyte
/// overlap, innermost, whose size is `(last byte & 3) + 1`. Throws
/// [MobiError] when the entries are longer than the record.
int mobiTextLength(Uint8List record, int flags) {
  var size = record.length;
  var bits = (flags & 0xFFFF) >> 1;
  while (bits != 0) {
    if ((bits & 1) != 0) {
      final entry = _backwardVarint(record, size);
      if (entry > size) {
        throw MobiError(
          MobiProblem.corrupt,
          'trailing entry of $entry bytes in a record of $size',
        );
      }
      size -= entry;
    }
    bits >>= 1;
  }
  if ((flags & 1) != 0) {
    if (size == 0) {
      throw const MobiError(MobiProblem.corrupt, 'no multibyte entry');
    }
    final overlap = (record[size - 1] & 3) + 1;
    if (overlap > size) {
      throw const MobiError(MobiProblem.corrupt, 'multibyte entry too long');
    }
    size -= overlap;
  }
  return size;
}

/// The size read backwards from the byte before [end]: 7 bits per byte,
/// least significant first, ending at a byte with its top bit set, at most
/// four bytes (28 bits, so no overflow).
int _backwardVarint(Uint8List data, int end) {
  if (end <= 0) {
    throw const MobiError(MobiProblem.corrupt, 'trailing entry missing');
  }
  var result = 0;
  var shift = 0;
  var p = end;
  while (true) {
    final v = data[p - 1];
    result |= (v & 0x7F) << shift;
    shift += 7;
    p--;
    if ((v & 0x80) != 0 || shift >= 28 || p == 0) return result;
  }
}

/// Writes decompressed bytes up to a fixed cap.
final class _Out {
  _Out(this.cap) : _b = Uint8List(cap < 4096 ? cap : 4096);

  final int cap;
  Uint8List _b;
  int n = 0;

  void _grow(int need) {
    if (need > cap) {
      throw MobiError(
        MobiProblem.overLimit,
        'record decompresses past $cap bytes',
      );
    }
    var size = _b.length * 2;
    if (size < need) size = need;
    if (size > cap) size = cap;
    final next = Uint8List(size)..setRange(0, n, _b);
    _b = next;
  }

  void add(int byte) {
    if (n == _b.length) _grow(n + 1);
    _b[n++] = byte;
  }

  void addAll(Uint8List bytes) {
    if (n + bytes.length > _b.length) _grow(n + bytes.length);
    _b.setRange(n, n + bytes.length, bytes);
    n += bytes.length;
  }

  /// Copies [length] bytes from [distance] back, byte by byte (the source
  /// may overlap the bytes being written).
  void copyBack(int distance, int length) {
    if (distance <= 0 || distance > n) {
      throw MobiError(
        MobiProblem.corrupt,
        'back-reference $distance before the start (at $n)',
      );
    }
    if (n + length > _b.length) _grow(n + length);
    var from = n - distance;
    for (var i = 0; i < length; i++) {
      _b[n++] = _b[from++];
    }
  }

  Uint8List done() => Uint8List.sublistView(_b, 0, n);
}

/// Decompresses one PalmDOC (LZ77 variant) record, producing at most [cap]
/// bytes. Bytes 0x01 to 0x08 copy that many literal bytes; 0x80 to 0xBF
/// start a two-byte back-reference (11-bit distance, 3-bit length + 3);
/// 0xC0 to 0xFF are a space followed by `byte ^ 0x80`; others are literal.
Uint8List decompressPalmDoc(Uint8List input, int cap) {
  final out = _Out(cap);
  var i = 0;
  final len = input.length;
  while (i < len) {
    final c = input[i++];
    if (c >= 1 && c <= 8) {
      if (c > len - i) {
        throw const MobiError(MobiProblem.corrupt, 'literal run cut off');
      }
      out.addAll(Uint8List.sublistView(input, i, i + c));
      i += c;
    } else if (c < 0x80) {
      out.add(c);
    } else if (c >= 0xC0) {
      out
        ..add(0x20)
        ..add(c ^ 0x80);
    } else {
      if (i >= len) {
        throw const MobiError(MobiProblem.corrupt, 'back-reference cut off');
      }
      final pair = ((c << 8) | input[i++]) & 0x3FFF;
      out.copyBack(pair >> 3, (pair & 7) + 3);
    }
  }
  return out.done();
}

/// One dictionary phrase of a CDIC record: its bytes and whether they are
/// literal (flag 0x8000) or themselves HUFF-compressed.
final class _Phrase {
  _Phrase(this.bytes, this.literal);

  final Uint8List bytes;
  final bool literal;
  Uint8List? decoded;
  bool busy = false;
}

/// A HUFF/CDIC decoder built from the HUFF record and its CDIC records.
/// [codesLeft] is the book's code budget, shared by every record decoded.
final class HuffCdicDecoder {
  HuffCdicDecoder._(this._dict1, this._minCode, this._maxCode, this._phrases);

  /// Builds the decoder. Throws [MobiError] for a table that is malformed
  /// or over the dictionary limits.
  factory HuffCdicDecoder(Uint8List huff, List<Uint8List> cdics) {
    mobiCheck(
      huff.length >= 24 &&
          String.fromCharCodes(huff, 0, 4) == 'HUFF' &&
          ByteData.sublistView(huff).getUint32(4) == 0x18,
      MobiProblem.corrupt,
      'not a HUFF record',
    );
    final h = ByteData.sublistView(huff);
    final off1 = h.getUint32(8);
    final off2 = h.getUint32(12);
    mobiCheck(
      off1 <= huff.length - 1024 && off2 <= huff.length - 256,
      MobiProblem.corrupt,
      'HUFF tables outside the record',
    );
    // dict1: per top byte of a code, its length, whether that length is
    // final, and the (left-aligned) largest code of that length.
    final dict1 = Int64List(256 * 3);
    for (var i = 0; i < 256; i++) {
      final v = h.getUint32(off1 + 4 * i);
      final codeLength = v & 0x1F;
      final term = (v & 0x80) != 0;
      mobiCheck(codeLength != 0, MobiProblem.corrupt, 'zero code length');
      mobiCheck(
        codeLength > 8 || term,
        MobiProblem.corrupt,
        'short code not terminal',
      );
      dict1[3 * i] = codeLength;
      dict1[3 * i + 1] = term ? 1 : 0;
      dict1[3 * i + 2] = (((v >> 8) + 1) << (32 - codeLength)) - 1;
    }
    final minCode = Int64List(33);
    final maxCode = Int64List(33);
    for (var len = 1; len <= 32; len++) {
      final lo = h.getUint32(off2 + 8 * (len - 1));
      final hi = h.getUint32(off2 + 8 * (len - 1) + 4);
      minCode[len] = lo << (32 - len);
      // (hi + 1) << 31 is 2^63 only for len 1 with hi 0xFFFFFFFF: saturate
      // instead of wrapping (every other case fits in 63 bits).
      maxCode[len] = len == 1 && hi == 0xFFFFFFFF
          ? 0x7FFFFFFFFFFFFFFF
          : ((hi + 1) << (32 - len)) - 1;
    }
    final phrases = <_Phrase>[];
    for (final cdic in cdics) {
      _loadCdic(cdic, phrases);
    }
    return HuffCdicDecoder._(dict1, minCode, maxCode, phrases);
  }

  final Int64List _dict1;
  final Int64List _minCode;
  final Int64List _maxCode;
  final List<_Phrase> _phrases;

  int _cacheBytes = 0;

  /// Codes this decoder may still decode for the whole book.
  int codesLeft = CompanionTextLimits.maxMobiHuffCodesPerBook;
  int _recordCodes = 0;

  int get phraseCount => _phrases.length;

  static void _loadCdic(Uint8List cdic, List<_Phrase> phrases) {
    mobiCheck(
      cdic.length >= 16 &&
          String.fromCharCodes(cdic, 0, 4) == 'CDIC' &&
          ByteData.sublistView(cdic).getUint32(4) == 0x10,
      MobiProblem.corrupt,
      'not a CDIC record',
    );
    final d = ByteData.sublistView(cdic);
    final total = d.getUint32(8);
    final bits = d.getUint32(12);
    mobiCheck(
      bits <= CompanionTextLimits.maxMobiCdicBits,
      MobiProblem.overLimit,
      'CDIC of $bits bits',
    );
    mobiCheck(
      total <= CompanionTextLimits.maxMobiHuffPhrases,
      MobiProblem.overLimit,
      'dictionary of $total phrases',
    );
    mobiCheck(
      total >= phrases.length,
      MobiProblem.corrupt,
      'CDIC phrase count below the phrases read',
    );
    final left = total - phrases.length;
    final n = left < (1 << bits) ? left : 1 << bits;
    mobiCheck(
      16 + 2 * n <= cdic.length,
      MobiProblem.corrupt,
      'CDIC offsets outside the record',
    );
    for (var i = 0; i < n; i++) {
      final off = d.getUint16(16 + 2 * i);
      if (off + 18 > cdic.length) {
        throw const MobiError(MobiProblem.corrupt, 'CDIC phrase outside');
      }
      final blen = d.getUint16(16 + off);
      final length = blen & 0x7FFF;
      if (length > cdic.length - 18 - off) {
        throw const MobiError(MobiProblem.corrupt, 'CDIC phrase cut off');
      }
      phrases.add(
        _Phrase(
          Uint8List.sublistView(cdic, 18 + off, 18 + off + length),
          (blen & 0x8000) != 0,
        ),
      );
    }
  }

  /// Decompresses one text record, producing at most [cap] bytes.
  Uint8List decompress(Uint8List input, int cap) {
    _recordCodes = 0;
    final out = _Out(cap);
    _unpack(input, out, 0);
    return out.done();
  }

  void _count() {
    if (++_recordCodes > CompanionTextLimits.maxMobiHuffCodesPerRecord ||
        --codesLeft < 0) {
      throw const MobiError(
        MobiProblem.overLimit,
        'HUFF/CDIC decoding over its work budget',
      );
    }
  }

  /// The 32 bits of [data] starting at bit [pos], zero past the end.
  static int _peek32(Uint8List data, int pos) {
    final byte = pos >> 3;
    var v = 0;
    for (var k = 0; k < 5; k++) {
      final i = byte + k;
      v = (v << 8) | (i < data.length ? data[i] : 0);
    }
    return (v >> (8 - (pos & 7))) & 0xFFFFFFFF;
  }

  void _unpack(Uint8List data, _Out out, int depth) {
    if (depth > CompanionTextLimits.maxMobiHuffDepth) {
      throw const MobiError(
        MobiProblem.overLimit,
        'HUFF/CDIC phrases nested too deep',
      );
    }
    final totalBits = data.length * 8;
    var pos = 0;
    while (true) {
      final code = _peek32(data, pos);
      final top = code >> 24;
      var codeLength = _dict1[3 * top];
      var maxCode = _dict1[3 * top + 2];
      if (_dict1[3 * top + 1] == 0) {
        while (code < _minCode[codeLength]) {
          codeLength++;
          if (codeLength > 32) {
            throw const MobiError(MobiProblem.corrupt, 'no HUFF code fits');
          }
        }
        maxCode = _maxCode[codeLength];
      }
      pos += codeLength;
      if (pos > totalBits) return;
      _count();
      final r = (maxCode - code) >> (32 - codeLength);
      if (r < 0 || r >= _phrases.length) {
        throw MobiError(MobiProblem.corrupt, 'HUFF phrase $r not in table');
      }
      final phrase = _phrases[r];
      if (phrase.literal) {
        out.addAll(phrase.bytes);
        continue;
      }
      final cached = phrase.decoded;
      if (cached != null) {
        out.addAll(cached);
        continue;
      }
      if (phrase.busy) {
        throw const MobiError(
          MobiProblem.corrupt,
          'HUFF phrase refers to itself',
        );
      }
      phrase.busy = true;
      try {
        final start = out.n;
        _unpack(phrase.bytes, out, depth + 1);
        final length = out.n - start;
        if (_cacheBytes + length <= CompanionTextLimits.maxMobiHuffCacheBytes) {
          phrase.decoded = Uint8List.fromList(
            Uint8List.sublistView(out._b, start, out.n),
          );
          _cacheBytes += length;
        }
      } finally {
        phrase.busy = false;
      }
    }
  }
}

/// Finds where a raw deflate stream (RFC 1951) ends, without inflating it.
///
/// `dart:io`'s inflater gives the bytes it could produce and never says
/// whether it saw the end of the stream, nor how much of its input it used.
/// The package archive reader needs both (add-plugin-runtime task 1.23), so
/// this walks the same bits as an inflater, following block headers and
/// Huffman codes, and drops the symbols instead of building output.
///
/// It runs on hostile input: one forward pass, no recursion, every step
/// consumes at least one bit of the input, and the only memory is a few small
/// tables of fixed size that all blocks share.
library;

import 'dart:typed_data';

/// The offset just after the last byte of the deflate stream that starts at
/// [start] in [bytes], or null when the stream is malformed or does not end
/// before [end].
///
/// The byte that holds the last bit of the final block counts as part of the
/// stream; its unused high bits are ignored, as every inflater does. Match
/// distances that reach before the start of the output are not noticed (there
/// is no output here): the inflater refuses those.
int? deflateStreamEnd(Uint8List bytes, int start, int end) =>
    _DeflateWalker(bytes, start, end).run();

// not-a-limit: RFC 1951, a Huffman code has at most 15 bits
const _maxCodeBits = 15;

// not-a-limit: RFC 1951, the symbol that ends a block
const _endOfBlock = 256;

// not-a-limit: RFC 1951, literal/length symbols 286 and 287 never occur
const _literalSymbols = 286;

// not-a-limit: RFC 1951, distance symbols 30 and 31 never occur
const _distanceSymbols = 30;

/// Extra bits after the length symbols 257 to 285.
const _lengthExtraBits = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, //
  2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0,
];

/// The order in which a dynamic block lists its code length code.
const _codeLengthOrder = [
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, //
];

// not-a-limit: RFC 1951, section 3.2.6, distance codes of a fixed block
const _fixedDistanceSymbols = 32;

/// RFC 1951, section 3.2.6: how many symbols in a row have a code of how many
/// bits in a fixed block, the literal/length symbols first.
const _fixedLengths = [
  // not-a-limit: the numbers of that section
  (144, 8), (112, 9), (24, 7), (8, 8), //
  (_fixedDistanceSymbols, 5),
];

/// A canonical Huffman code: how many codes each length has, and the symbols
/// in code order.
class _Code {
  _Code(int symbols) : _symbols = Uint16List(symbols);

  final Uint16List _count = Uint16List(_maxCodeBits + 1);
  final Uint16List _next = Uint16List(_maxCodeBits + 1);
  final Uint16List _symbols;

  /// Loads the code whose lengths are `lengths[from]` to `lengths[to - 1]`.
  /// False for a set zlib refuses too: over-subscribed, or incomplete; with
  /// [allowSparse] (literal and distance codes) no code at all and one single
  /// code of one bit are allowed, and an unassigned code fails when it is met.
  bool load(Uint8List lengths, int from, int to, {required bool allowSparse}) {
    _count.fillRange(0, _count.length, 0);
    for (var i = from; i < to; i++) {
      _count[lengths[i]]++;
    }
    final used = to - from - _count[0];
    _count[0] = 0;
    var free = 1;
    for (var bits = 1; bits <= _maxCodeBits; bits++) {
      free = (free << 1) - _count[bits];
      if (free < 0) return false;
      _next[bits] = _next[bits - 1] + _count[bits - 1];
    }
    final sparse = used == 0 || (used == 1 && _count[1] == 1);
    if (free > 0 && !(allowSparse && sparse)) return false;
    for (var i = from; i < to; i++) {
      final bits = lengths[i];
      if (bits != 0) _symbols[_next[bits]++] = i - from;
    }
    return true;
  }
}

/// The code of fixed Huffman blocks. All 288 and 32 symbols take part in it,
/// although the last two of each are refused when they occur.
final (_Code, _Code) _fixedCodes = () {
  final lengths = Uint8List.fromList([
    for (final (symbols, bits) in _fixedLengths)
      for (var i = 0; i < symbols; i++) bits,
  ]);
  final split = lengths.length - _fixedDistanceSymbols;
  final literals = _Code(split)..load(lengths, 0, split, allowSparse: false);
  final distances = _Code(_fixedDistanceSymbols)
    ..load(lengths, split, lengths.length, allowSparse: false);
  return (literals, distances);
}();

class _DeflateWalker {
  _DeflateWalker(this._bytes, this._at, this._end);

  final Uint8List _bytes;
  final int _end;

  /// Next byte to load into [_hold].
  int _at;

  /// Loaded bits that are not consumed yet, the next one lowest.
  int _hold = 0;

  /// How many bits [_hold] has.
  int _held = 0;

  late final _Code _literals = _Code(_literalSymbols);
  late final _Code _distances = _Code(_distanceSymbols);
  late final _Code _lengthCode = _Code(_codeLengthOrder.length);
  late final Uint8List _lengths = Uint8List(_literalSymbols + _distanceSymbols);

  int? run() {
    while (true) {
      final header = _bits(3);
      if (header < 0) return null;
      final ok = switch (header >> 1) {
        0 => _stored(),
        1 => _compressed(_fixedCodes.$1, _fixedCodes.$2),
        2 => _dynamicCodes() && _compressed(_literals, _distances),
        _ => false,
      };
      if (!ok) return null;
      // Whole bytes still in the buffer were loaded but not used.
      if ((header & 1) == 1) return _at - (_held >> 3);
    }
  }

  /// Loads bytes until at least 48 bits are held or the input is used up.
  void _fill() {
    while (_held < 48 && _at < _end) {
      _hold |= _bytes[_at++] << _held;
      _held += 8;
    }
  }

  /// The next [n] bits (at most 16), or -1 when the input ends before them.
  int _bits(int n) {
    if (_held < n) {
      _fill();
      if (_held < n) return -1;
    }
    final value = _hold.toUnsigned(n);
    _hold >>= n;
    _held -= n;
    return value;
  }

  /// The next symbol of [code], or -1 when the input ends inside it or the
  /// bits are no code. Takes one bit per turn, at most [_maxCodeBits].
  int _symbol(_Code code) {
    if (_held < _maxCodeBits) _fill();
    final count = code._count;
    var hold = _hold;
    var value = 0;
    var first = 0;
    var index = 0;
    final most = _held < _maxCodeBits ? _held : _maxCodeBits;
    for (var bits = 1; bits <= most; bits++) {
      value |= hold & 1;
      hold >>= 1;
      final n = count[bits];
      if (value - first < n) {
        _hold = hold;
        _held -= bits;
        return code._symbols[index + value - first];
      }
      index += n;
      first = (first + n) << 1;
      value <<= 1;
    }
    return -1;
  }

  bool _stored() {
    // The rest of the current byte is unused; the bytes after it that are
    // already loaded are given back.
    _at -= _held >> 3;
    _hold = 0;
    _held = 0;
    final length = _bits(16);
    final check = _bits(16);
    if (length < 0 || check < 0 || length != (check ^ 0xFFFF)) return false;
    _at -= _held >> 3;
    _hold = 0;
    _held = 0;
    if (length > _end - _at) return false;
    _at += length;
    return true;
  }

  bool _compressed(_Code literals, _Code distances) {
    while (true) {
      final symbol = _symbol(literals);
      if (symbol < 0) return false;
      if (symbol < _endOfBlock) continue;
      if (symbol == _endOfBlock) return true;
      if (symbol >= _literalSymbols) return false;
      if (_bits(_lengthExtraBits[symbol - _endOfBlock - 1]) < 0) return false;
      final distance = _symbol(distances);
      if (distance < 0 || distance >= _distanceSymbols) return false;
      if (distance >= 4 && _bits((distance >> 1) - 1) < 0) return false;
    }
  }

  /// Reads the two codes at the start of a dynamic block.
  bool _dynamicCodes() {
    final literalBits = _bits(5);
    final distanceBits = _bits(5);
    final lengthBits = _bits(4);
    if (literalBits < 0 || distanceBits < 0 || lengthBits < 0) return false;
    final literals = literalBits + _endOfBlock + 1;
    final distances = distanceBits + 1;
    if (literals > _literalSymbols || distances > _distanceSymbols) {
      return false;
    }

    final lengths = _lengths;
    lengths.fillRange(0, _codeLengthOrder.length, 0);
    for (var i = 0; i < lengthBits + 4; i++) {
      final n = _bits(3);
      if (n < 0) return false;
      lengths[_codeLengthOrder[i]] = n;
    }
    if (!_lengthCode.load(
      lengths,
      0,
      _codeLengthOrder.length,
      allowSparse: false,
    )) {
      return false;
    }

    final total = literals + distances;
    var i = 0;
    while (i < total) {
      final symbol = _symbol(_lengthCode);
      if (symbol < 0) return false;
      if (symbol < 16) {
        lengths[i++] = symbol;
        continue;
      }
      if (symbol == 16 && i == 0) return false;
      final value = symbol == 16 ? lengths[i - 1] : 0;
      final (extra, base) = switch (symbol) {
        16 => (2, 3),
        17 => (3, 3),
        _ => (7, 11),
      };
      final more = _bits(extra);
      if (more < 0 || base + more > total - i) return false;
      lengths.fillRange(i, i + base + more, value);
      i += base + more;
    }
    if (lengths[_endOfBlock] == 0) return false;
    return _literals.load(lengths, 0, literals, allowSparse: true) &&
        _distances.load(lengths, literals, total, allowSparse: true);
  }
}

/// Shared pieces of the text format fuzz test (add-companion-texts task 2.21):
/// the seeded random source, what a mutation promises, and the case the three
/// format builders hand to the checker.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// What the rules say about a mutated file.
///
/// * [reject]: the file certainly breaks a documented rule, so it must be
///   refused (with one of the case's allowed reasons when it names any);
/// * [accept]: the mutation certainly changes nothing the rules look at, so
///   the book must be accepted;
/// * [unknown]: either outcome is fine; only the property is checked.
enum Cert { reject, accept, unknown }

/// What one mutation promises.
class Mut {
  const Mut(this.kind, this.cert, [this.reasons]);

  final String kind;
  final Cert cert;

  /// The refusals a [Cert.reject] may end with; null means any.
  final Set<TextRefusal>? reasons;
}

/// One input and what is known about it.
class FuzzCase {
  FuzzCase(this.format, this.bytes, this.muts, this.forbidden);

  /// `epub`, `mobi` or `txt`.
  final String format;
  Uint8List bytes;
  final List<Mut> muts;

  /// Sentinel strings that must not appear anywhere in an accepted book:
  /// they were planted in scripts, event handlers, hidden or remote content.
  final List<String> forbidden;

  /// A single mutation keeps its own promise; all-benign stays benign; any
  /// mix is open (a later mutation might undo an earlier one).
  Cert get cert {
    if (muts.isEmpty) return Cert.accept;
    if (muts.length == 1) return muts.first.cert;
    if (muts.every((m) => m.cert == Cert.accept)) return Cert.accept;
    return Cert.unknown;
  }

  Set<TextRefusal>? get reasons =>
      muts.length == 1 && muts.first.cert == Cert.reject
      ? muts.first.reasons
      : null;

  List<String> get kinds => [for (final m in muts) m.kind];
}

/// A seeded random source with the helpers the builders use.
class Rng {
  Rng(int seed) : r = Random(seed);
  final Random r;

  int n(int max) => max <= 0 ? 0 : r.nextInt(max);
  int range(int lo, int hi) => lo + n(hi - lo + 1);
  bool chance(double p) => r.nextDouble() < p;
  T pick<T>(List<T> items) => items[n(items.length)];
  Uint8List bytes(int length) =>
      Uint8List.fromList([for (var i = 0; i < length; i++) r.nextInt(256)]);
  String text(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++) 0x61 + r.nextInt(26),
  ]);

  /// Index drawn by weights.
  int weighted(List<double> weights) {
    final total = weights.fold(0.0, (a, b) => a + b);
    var x = r.nextDouble() * total;
    for (var i = 0; i < weights.length; i++) {
      x -= weights[i];
      if (x < 0) return i;
    }
    return weights.length - 1;
  }

  /// A 32-bit value that tends to sit on an edge.
  int edge32() => pick([
    0,
    1,
    2,
    0x7F,
    0x80,
    0xFF,
    0x100,
    0x7FFF,
    0x8000,
    0xFFFF,
    0x10000,
    0x7FFFFFFF,
    0x80000000,
    0xFFFFFFFF,
    0xFFFFFFFE,
    r.nextInt(1 << 31),
    r.nextInt(4096),
  ]);

  /// A sentence of [words] words from a pool of about 400, so the text
  /// deflates like prose (about 3:1), not like padding.
  String sentence(int words) {
    final b = StringBuffer();
    for (var i = 0; i < words; i++) {
      if (i > 0) b.write(' ');
      b.write(_pool[n(_pool.length)]);
    }
    return b.toString();
  }

  static final List<String> _pool = () {
    final g = Random(42);
    return [
      for (var i = 0; i < 400; i++)
        String.fromCharCodes([
          for (var j = 0; j < 2 + g.nextInt(8); j++) 0x61 + g.nextInt(26),
        ]),
    ];
  }();
}

/// Little-endian and big-endian writers and readers over a byte list.
extension ByteEdits on Uint8List {
  ByteData get view => ByteData.sublistView(this);

  void put32(int at, int v) {
    if (at >= 0 && at + 4 <= length) view.setUint32(at, v & 0xFFFFFFFF);
  }

  void put16(int at, int v) {
    if (at >= 0 && at + 2 <= length) view.setUint16(at, v & 0xFFFF);
  }

  int get32(int at) => at >= 0 && at + 4 <= length ? view.getUint32(at) : 0;
  int get16(int at) => at >= 0 && at + 2 <= length ? view.getUint16(at) : 0;
}

/// Byte-level damage on a finished file, shared by the three formats. The
/// result is open: nothing certain follows from random damage.
Mut damageBytes(Rng r, FuzzCase c, {int keepHead = 0}) {
  var b = c.bytes;
  final kind = r.n(9);
  int at() =>
      b.isEmpty ? 0 : keepHead + r.n((b.length - keepHead).clamp(1, b.length));
  switch (kind) {
    case 0:
      for (var i = 0; i < r.range(1, 8) && b.isNotEmpty; i++) {
        b[at()] ^= 1 << r.n(8);
      }
      c.bytes = b;
      return const Mut('bytes.bitflip', Cert.unknown);
    case 1:
      for (var i = 0; i < r.range(1, 8) && b.isNotEmpty; i++) {
        b[at()] = r.n(256);
      }
      return const Mut('bytes.set', Cert.unknown);
    case 2:
      c.bytes = Uint8List.sublistView(b, 0, b.isEmpty ? 0 : at());
      return const Mut('bytes.truncate', Cert.unknown);
    case 3:
      final p = at();
      c.bytes = Uint8List.fromList([
        ...b.sublist(0, p),
        ...r.bytes(r.range(1, 64)),
        ...b.sublist(p),
      ]);
      return const Mut('bytes.insert', Cert.unknown);
    case 4:
      final p = at();
      final q = (p + r.range(1, 200)).clamp(p, b.length);
      c.bytes = Uint8List.fromList([...b.sublist(0, p), ...b.sublist(q)]);
      return const Mut('bytes.delete', Cert.unknown);
    case 5:
      final p = at();
      final q = (p + r.range(1, 400)).clamp(p, b.length);
      final dup = b.sublist(p, q);
      c.bytes = Uint8List.fromList([
        ...b.sublist(0, q),
        ...dup,
        ...b.sublist(q),
      ]);
      return const Mut('bytes.duplicate', Cert.unknown);
    case 6:
      final p = at();
      final q = (p + r.range(1, 400)).clamp(p, b.length);
      b = Uint8List.fromList(b);
      for (var i = p; i < q; i++) {
        b[i] = 0;
      }
      c.bytes = b;
      return const Mut('bytes.zero', Cert.unknown);
    case 7:
      final p = at();
      final w = r.pick([2, 4]);
      if (w == 4) {
        b.put32(p, r.edge32());
      } else {
        b.put16(p, r.edge32());
      }
      return const Mut('bytes.field', Cert.unknown);
    default:
      c.bytes = Uint8List.fromList([...b, ...r.bytes(r.range(1, 300))]);
      return const Mut('bytes.append', Cert.unknown);
  }
}

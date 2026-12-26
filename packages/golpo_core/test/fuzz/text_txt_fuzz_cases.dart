/// TXT cases of the text format fuzz test: a valid plain text book mutated by
/// encoding, content and byte damage (add-companion-texts task 2.21; design
/// D6 "TXT decoding", spec "TXT decoding").
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import 'text_fuzz_common.dart';

enum _Enc { utf8, utf8Bom, utf16leBom, utf16beBom, utf16le, utf16be, latin1 }

class _Txt {
  _Txt(this.text);
  String text;
  _Enc enc = _Enc.utf8;

  /// Set by a mutation that wants exact bytes.
  Uint8List? raw;
}

/// The mutators, each `(rng, state) -> promise`.
final List<(double, Mut Function(Rng, _Txt))> _mutators = [
  (3, _utf8Bom),
  (3, _utf16Bom),
  (3, _utf16Bare),
  (3, _latin1),
  (3, _invalidUtf8),
  (2, _nul),
  (3, _longLine),
  (2, _noBreaks),
  (2, _onlyBreaks),
  (3, _oddWhitespace),
  (2, _manyHeadings),
  (2, _empty),
  (2, _replacementChars),
  (2, _controlChars),
  (3, _headingShapes),
  (2, _hugeParagraph),
  (2, _lineEndings),
  (1, _bomOnly),
  (2, _loneSurrogates),
  (2, _repeatedBlock),
];

/// The base book: 300 to 1500 words in paragraphs, a few chapter headings,
/// accented letters, either hard wrapped or one line per paragraph.
String _baseText(Rng r) {
  final b = StringBuffer();
  final wrap = r.chance(0.4) ? r.range(60, 78) : 0;
  final chapters = r.range(1, 5);
  String para(int words) {
    final s = r.sentence(words);
    final accented = r.chance(0.3) ? ' café naïve smörgåsbord “quoted” —' : '';
    final full = '${s[0].toUpperCase()}${s.substring(1)}.$accented';
    if (wrap == 0) return full;
    final out = StringBuffer();
    var col = 0;
    for (final w in full.split(' ')) {
      if (col + w.length + 1 > wrap && col > 0) {
        out.write('\n');
        col = 0;
      } else if (col > 0) {
        out.write(' ');
        col++;
      }
      out.write(w);
      col += w.length;
    }
    return out.toString();
  }

  b.write('${r.sentence(3)}\n\n');
  for (var c = 1; c <= chapters; c++) {
    b.write(
      '${r.pick(['Chapter $c', 'CHAPTER $c', 'Chapter ${_roman(c)}.'])}\n\n',
    );
    for (var p = 0; p < r.range(4, 12); p++) {
      b.write('${para(r.range(30, 90))}\n\n');
    }
  }
  return b.toString();
}

String _roman(int n) => const ['', 'I', 'II', 'III', 'IV', 'V'][n.clamp(0, 5)];

/// A TXT case from [seed]'s random source.
FuzzCase txtCase(Rng r) {
  final s = _Txt(_baseText(r));
  final c = FuzzCase('txt', Uint8List(0), [], []);
  final count = r.pick([0, 1, 1, 1, 2, 3]);
  for (var i = 0; i < count; i++) {
    final weights = [for (final m in _mutators) m.$1];
    c.muts.add(_mutators[r.weighted(weights)].$2(r, s));
  }
  c.bytes = s.raw ?? _encode(s.text, s.enc);
  if (r.chance(0.2)) c.muts.add(damageBytes(r, c));
  return c;
}

Uint8List _encode(String t, _Enc e) {
  switch (e) {
    case _Enc.utf8:
      return Uint8List.fromList(utf8.encode(t));
    case _Enc.utf8Bom:
      return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(t)]);
    case _Enc.utf16leBom:
      return Uint8List.fromList([0xFF, 0xFE, ..._utf16(t, little: true)]);
    case _Enc.utf16beBom:
      return Uint8List.fromList([0xFE, 0xFF, ..._utf16(t, little: false)]);
    case _Enc.utf16le:
      return Uint8List.fromList(_utf16(t, little: true));
    case _Enc.utf16be:
      return Uint8List.fromList(_utf16(t, little: false));
    case _Enc.latin1:
      return Uint8List.fromList([
        for (final u in t.codeUnits) u < 0x100 ? u : 0x3F,
      ]);
  }
}

List<int> _utf16(String t, {required bool little}) => [
  for (final u in t.codeUnits)
    ...(little ? [u & 0xFF, u >> 8] : [u >> 8, u & 0xFF]),
];

Mut _utf8Bom(Rng r, _Txt s) {
  s.enc = _Enc.utf8Bom;
  return const Mut('enc.utf8-bom', Cert.accept);
}

Mut _utf16Bom(Rng r, _Txt s) {
  s.enc = r.chance(0.5) ? _Enc.utf16leBom : _Enc.utf16beBom;
  return const Mut('enc.utf16-bom', Cert.accept);
}

Mut _utf16Bare(Rng r, _Txt s) {
  s.enc = r.chance(0.5) ? _Enc.utf16le : _Enc.utf16be;
  return const Mut('enc.utf16-no-bom', Cert.unknown);
}

Mut _latin1(Rng r, _Txt s) {
  s.enc = _Enc.latin1;
  return const Mut('enc.latin1', Cert.unknown);
}

Mut _invalidUtf8(Rng r, _Txt s) {
  final b = Uint8List.fromList(utf8.encode(s.text));
  final share = r.pick([0.0005, 0.005, 0.02, 0.3]);
  final n = (b.length * share).ceil().clamp(1, b.length);
  for (var i = 0; i < n; i++) {
    b[r.n(b.length)] = r.pick([0x80, 0xC0, 0xC1, 0xF5, 0xFF, 0xE2, 0xA0]);
  }
  s.raw = b;
  return const Mut('enc.invalid-utf8', Cert.unknown);
}

Mut _nul(Rng r, _Txt s) {
  final b = Uint8List.fromList(utf8.encode(s.text));
  final n = r.range(1, 5);
  for (var i = 0; i < n; i++) {
    b[r.n(b.length.clamp(1, 16000))] = 0;
  }
  s.raw = b;
  return const Mut('content.nul', Cert.reject);
}

Mut _longLine(Rng r, _Txt s) {
  final n = r.pick([2000, 50000, 400000, 2500000]);
  final spaced = r.chance(0.5);
  final b = StringBuffer();
  final word = r.text(r.range(1, 12));
  while (b.length < n) {
    b.write(spaced ? '$word ' : word);
  }
  s.text = b.toString();
  return Mut(spaced ? 'content.long-line' : 'content.long-word', Cert.unknown);
}

Mut _noBreaks(Rng r, _Txt s) {
  s.text = s.text.replaceAll(RegExp(r'[\r\n]+'), ' ');
  return const Mut('content.no-breaks', Cert.unknown);
}

Mut _onlyBreaks(Rng r, _Txt s) {
  final n = r.pick([1, 10, 5000, 300000]);
  s.text = r.pick(['\n', '\r\n', '\r', '\n\n\n']) * n;
  return const Mut('content.only-breaks', Cert.reject);
}

Mut _oddWhitespace(Rng r, _Txt s) {
  const odd = [
    '\u00A0',
    '\u2028',
    '\u2029',
    '\u200B',
    '\t',
    '\f',
    '\v',
    '\u3000',
    '\u2003',
    '\u0085',
    '\r',
    '\u00AD',
    '\u200E',
    '\u202E',
    '\uFEFF',
  ];
  final share = r.pick([0.01, 0.1, 0.6]);
  s.text = s.text.replaceAllMapped(
    ' ',
    (m) => r.chance(share) ? r.pick(odd) : ' ',
  );
  return const Mut('content.odd-whitespace', Cert.unknown);
}

Mut _manyHeadings(Rng r, _Txt s) {
  final n = r.pick([50, 4999, 5001, 6500]);
  final b = StringBuffer();
  final filler = r.sentence(22);
  for (var i = 1; i <= n; i++) {
    b.write('Chapter $i\n\n$filler.\n\n');
  }
  s.text = b.toString();
  return const Mut('content.many-headings', Cert.unknown);
}

Mut _empty(Rng r, _Txt s) {
  final k = r.n(3);
  if (k == 0) {
    s.raw = Uint8List(0);
    return const Mut('size.empty', Cert.reject, {TextRefusal.empty});
  }
  if (k == 1) {
    s.raw = Uint8List.fromList([
      r.pick([0x20, 0x0A, 0x41, 0x00, 0xFF]),
    ]);
    return const Mut('size.one-byte', Cert.unknown);
  }
  s.text = ' ' * r.range(1, 5000);
  return const Mut('content.spaces-only', Cert.reject);
}

Mut _replacementChars(Rng r, _Txt s) {
  final runes = s.text.runes.toList();
  final n = (runes.length * r.pick([0.02, 0.1, 0.5])).ceil().clamp(
    1,
    runes.length,
  );
  for (var i = 0; i < n; i++) {
    runes[r.n(runes.length)] = 0xFFFD;
  }
  s.text = String.fromCharCodes(runes);
  return const Mut('content.replacement-chars', Cert.reject, {
    TextRefusal.notReadableText,
  });
}

Mut _controlChars(Rng r, _Txt s) {
  final runes = s.text.runes.toList();
  final n = (runes.length * r.pick([0.05, 0.2])).ceil().clamp(1, runes.length);
  for (var i = 0; i < n; i++) {
    runes[r.n(runes.length)] = r.pick([1, 2, 3, 4, 5, 6, 7, 8, 14, 27, 127]);
  }
  s.text = String.fromCharCodes(runes);
  return const Mut('content.control-chars', Cert.reject);
}

Mut _headingShapes(Rng r, _Txt s) {
  const shapes = [
    'CHAPTER %',
    'Chapter %',
    'Chapter % - The Return',
    'PART %',
    'Book %',
    '%.',
    '% ',
    'CHAPTER ONE',
    'Prologue',
    'Epilogue',
    '* * *',
    '***',
    'I.',
    'II.',
    'XIV',
    'Contents',
    'Section %',
    '§ %',
    '#'
        ' %',
  ];
  final b = StringBuffer();
  final n = r.range(2, 40);
  for (var i = 1; i <= n; i++) {
    final shape = r.pick(shapes).replaceAll('%', '${r.pick([i, i, i + 1, 0])}');
    b.write(r.chance(0.1) ? '${'W' * r.range(60, 200)}\n' : '$shape\n');
    if (r.chance(0.7)) b.write('\n');
    b.write('${r.sentence(r.pick([3, 10, 30, 60]))}.\n\n');
  }
  s.text = b.toString();
  return const Mut('content.heading-shapes', Cert.unknown);
}

Mut _hugeParagraph(Rng r, _Txt s) {
  s.text = '${r.sentence(r.range(30000, 200000))}.\n';
  return const Mut('content.huge-paragraph', Cert.unknown);
}

Mut _lineEndings(Rng r, _Txt s) {
  final ending = r.pick(['\r', '\r\n', '\n\r', '\u2028', '\u0085']);
  s.text = s.text.replaceAll('\n', ending);
  return const Mut('content.line-endings', Cert.unknown);
}

Mut _bomOnly(Rng r, _Txt s) {
  s.raw = Uint8List.fromList(
    r.pick([
      [0xEF, 0xBB, 0xBF],
      [0xFF, 0xFE],
      [0xFE, 0xFF],
      [0xFF, 0xFE, 0x00, 0x00],
    ]),
  );
  return const Mut('content.bom-only', Cert.reject);
}

Mut _loneSurrogates(Rng r, _Txt s) {
  final u = s.text.codeUnits.toList();
  for (var i = 0; i < r.range(1, 40); i++) {
    u[r.n(u.length)] = r.pick([0xD800, 0xDBFF, 0xDC00, 0xDFFF]);
  }
  s.text = String.fromCharCodes(u);
  s.enc = r.pick([_Enc.utf16leBom, _Enc.utf16beBom, _Enc.utf16le]);
  return const Mut('enc.lone-surrogates', Cert.unknown);
}

Mut _repeatedBlock(Rng r, _Txt s) {
  final times = r.pick([2, 20, 200]);
  final limit = 1500000 ~/ s.text.length.clamp(1, 1500000);
  s.text = s.text * times.clamp(1, limit.clamp(1, 1000));
  return const Mut('content.repeated', Cert.unknown);
}

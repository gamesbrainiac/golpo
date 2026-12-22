/// The CSS subset (add-companion-texts task 2.23; design D4 "A CSS subset
/// ... is resolved with a small cascade for inline and linked local
/// stylesheets; everything else is ignored"; spec "EPUB rendering").
///
/// A small tokenizer and parser for the style sheets of a book, a selector
/// matcher and a cascade. What comes out is only [CssStyle]: typed values
/// (flags, enums and small step counts) for the properties the text model
/// can use. No CSS string, URL or number ever leaves this library, so the
/// model cannot carry one.
///
/// Honoured: `font-style`, `font-weight`, `text-align`, `text-indent`,
/// `margin` and `margin-top|right|bottom|left`, `vertical-align` (`sub` and
/// `super`), `display: none` and `visibility: hidden`. Every other property,
/// and every value that is not a plain keyword or number with a unit, is
/// dropped when it is parsed (so `url(...)`, strings, `expression(...)`,
/// `calc(...)`, `var(...)` and escapes never reach the cascade).
///
/// Selectors: type, `.class`, `#id`, `*`, compounds of those, the descendant
/// and child combinators, comma lists. A rule with any other selector
/// (attributes, pseudo-classes, pseudo-elements, sibling combinators,
/// namespaces) is ignored whole. `@media` blocks apply when the query is
/// empty, `all` or `screen` (or `only` of those), and are skipped otherwise;
/// `@import` of a local manifest style sheet is followed to a bounded depth,
/// remote or missing ones are ignored; `@font-face`, `@page`, `@namespace`,
/// `@charset`, `@keyframes`, `@supports` and unknown at-rules are skipped.
/// Nothing is ever fetched: a sheet is read only through the reader the
/// caller gives [CssBook].
///
/// Pure, deterministic and bounded by the limits in [CompanionTextLimits];
/// it never throws for any input.
library;

import '../ingest/limits.dart';
import 'epub_package_reader.dart' show resolveEpubHref;

/// A horizontal alignment the model can have.
enum CssAlign { left, right, center, justify }

/// Raised or lowered text.
enum CssVerticalAlign { baseline, sub, superscript }

/// The computed style of one element, reduced to what the model can use.
/// Counts are steps ([CompanionTextLimits.cssIndentStepPixels] and
/// [CompanionTextLimits.cssSpacingStepPixels] pixels), clamped.
final class CssStyle {
  const CssStyle({
    this.italic = false,
    this.bold = false,
    this.align,
    this.indentSteps = 0,
    this.marginLeftSteps = 0,
    this.marginRightSteps = 0,
    this.spaceBeforeSteps = 0,
    this.spaceAfterSteps = 0,
    this.vertical = CssVerticalAlign.baseline,
    this.hidden = false,
    this.invisible = false,
  });

  /// The style of the document root: nothing set.
  static const initial = CssStyle();

  /// Inherited.
  final bool italic;
  final bool bold;
  final CssAlign? align;

  /// First-line indent (`text-indent`); inherited.
  final int indentSteps;

  /// Not inherited.
  final int marginLeftSteps;
  final int marginRightSteps;
  final int spaceBeforeSteps;
  final int spaceAfterSteps;
  final CssVerticalAlign vertical;

  /// `display: none`: the element and its content are omitted.
  final bool hidden;

  /// `visibility: hidden` (inherited): the element's own text is omitted;
  /// a descendant may be visible again.
  final bool invisible;

  /// This style with the layout fields replaced (the others are kept).
  CssStyle copyWith({
    CssAlign? align,
    int? indentSteps,
    int? marginLeftSteps,
    int? marginRightSteps,
    int? spaceBeforeSteps,
    int? spaceAfterSteps,
  }) => CssStyle(
    italic: italic,
    bold: bold,
    align: align ?? this.align,
    indentSteps: indentSteps ?? this.indentSteps,
    marginLeftSteps: marginLeftSteps ?? this.marginLeftSteps,
    marginRightSteps: marginRightSteps ?? this.marginRightSteps,
    spaceBeforeSteps: spaceBeforeSteps ?? this.spaceBeforeSteps,
    spaceAfterSteps: spaceAfterSteps ?? this.spaceAfterSteps,
    vertical: vertical,
    hidden: hidden,
    invisible: invisible,
  );

  @override
  bool operator ==(Object other) =>
      other is CssStyle &&
      other.italic == italic &&
      other.bold == bold &&
      other.align == align &&
      other.indentSteps == indentSteps &&
      other.marginLeftSteps == marginLeftSteps &&
      other.marginRightSteps == marginRightSteps &&
      other.spaceBeforeSteps == spaceBeforeSteps &&
      other.spaceAfterSteps == spaceAfterSteps &&
      other.vertical == vertical &&
      other.hidden == hidden &&
      other.invisible == invisible;

  @override
  int get hashCode => Object.hash(
    italic,
    bold,
    align,
    indentSteps,
    marginLeftSteps,
    marginRightSteps,
    spaceBeforeSteps,
    spaceAfterSteps,
    vertical,
    hidden,
    invisible,
  );

  @override
  String toString() =>
      'CssStyle(${italic ? 'italic ' : ''}${bold ? 'bold ' : ''}'
      '${align?.name ?? ''} indent $indentSteps '
      'margins $marginLeftSteps/$marginRightSteps '
      'space $spaceBeforeSteps/$spaceAfterSteps ${vertical.name}'
      '${hidden ? ' hidden' : ''}${invisible ? ' invisible' : ''})';
}

/// What a selector can look at in an element.
final class CssElement {
  const CssElement(this.name, [this.id, this.classes = const []]);

  /// The lower-case local name.
  final String name;
  final String? id;
  final List<String> classes;
}

/// Whether a media query list applies to the reader: empty, `all`, `screen`
/// or `only` of those, in any comma list entry.
bool cssMediaAccepted(String media) {
  final text = media.trim().toLowerCase();
  if (text.isEmpty) return true;
  if (text.length > 200) return false;
  for (var q in text.split(',')) {
    q = q.trim();
    if (q.startsWith('only ')) q = q.substring(5).trim();
    if (q == 'all' || q == 'screen') return true;
  }
  return false;
}

// Properties and declarations.

enum _Prop {
  italic,
  bold,
  align,
  indent,
  marginLeft,
  marginRight,
  marginTop,
  marginBottom,
  vertical,
  displayNone,
  invisible,
}

final class _Decl {
  const _Decl(this.prop, this.value, this.important);
  final _Prop prop;

  /// A bool, a [CssAlign], a [CssVerticalAlign] or a pixel length (double).
  final Object value;
  final bool important;
}

final RegExp _importantRe = RegExp(r'\s*!\s*important\s*$');
final RegExp _plainValue = RegExp(r'^[a-z0-9.%+\-\s,]*$');
final RegExp _lengthRe = RegExp(r'^([+-]?(?:\d+\.?\d*|\.\d+))([a-z%]*)$');
final RegExp _spaces = RegExp(r'\s+');

double? _px(String v) {
  final m = _lengthRe.firstMatch(v);
  if (m == null) return null;
  final n = double.tryParse(m[1]!);
  if (n == null || n.isNaN || n.isInfinite) return null;
  const em = CompanionTextLimits.cssEmPixels;
  final px = switch (m[2]!) {
    '' => n == 0 ? 0.0 : null,
    'px' => n,
    'pt' => n * 4 / 3,
    'pc' => n * 16,
    'em' || 'rem' => n * em,
    'ex' || 'ch' => n * em / 2,
    '%' => n * CompanionTextLimits.cssPercentBasePixels / 100,
    'in' => n * 96,
    'cm' => n * 37.8,
    'mm' => n * 3.78,
    'q' => n * 0.945,
    _ => null,
  };
  if (px == null) return null;
  return px.clamp(-100000.0, 100000.0);
}

/// Steps of a legacy HTML length attribute (`<p width="2em">`): a bare
/// number is pixels. Null when it is not a length; never negative.
int? legacyIndentSteps(String raw) => _legacySteps(
  raw,
  CompanionTextLimits.cssIndentStepPixels,
  CompanionTextLimits.maxCssIndentSteps,
);

/// Like [legacyIndentSteps], in vertical spacing steps.
int? legacySpacingSteps(String raw) => _legacySteps(
  raw,
  CompanionTextLimits.cssSpacingStepPixels,
  CompanionTextLimits.maxCssSpacingSteps,
);

int? _legacySteps(String raw, int stepPixels, int max) {
  final v = raw.trim().toLowerCase();
  if (v.length > 16) return null;
  final px = _px(RegExp(r'^[+-]?[\d.]+$').hasMatch(v) ? '${v}px' : v);
  return px == null ? null : _steps(px, stepPixels, max);
}

double? _marginLength(String v) => v == 'auto' ? 0 : _px(v);

void _declare(String name, String raw, List<_Decl> out) {
  var value = raw;
  var important = false;
  final im = _importantRe.firstMatch(value);
  if (im != null) {
    important = true;
    value = value.substring(0, im.start);
  }
  value = value.trim();
  if (value.isEmpty || !_plainValue.hasMatch(value)) return;
  void add(_Prop p, Object v) => out.add(_Decl(p, v, important));
  switch (name) {
    case 'font-style':
      if (value == 'normal') {
        add(_Prop.italic, false);
      } else if (value == 'italic' || value.startsWith('oblique')) {
        add(_Prop.italic, true);
      }
    case 'font-weight':
      if (value == 'bold' || value == 'bolder') {
        add(_Prop.bold, true);
      } else if (value == 'normal' || value == 'lighter') {
        add(_Prop.bold, false);
      } else if (RegExp(r'^\d{1,4}$').hasMatch(value)) {
        add(_Prop.bold, int.parse(value) >= 600);
      }
    case 'text-align':
      final a = switch (value) {
        'left' || 'start' => CssAlign.left,
        'right' || 'end' => CssAlign.right,
        'center' => CssAlign.center,
        'justify' => CssAlign.justify,
        _ => null,
      };
      if (a != null) add(_Prop.align, a);
    case 'text-indent':
      final px = _px(value);
      if (px != null) add(_Prop.indent, px);
    case 'margin-left':
      final px = _marginLength(value);
      if (px != null) add(_Prop.marginLeft, px);
    case 'margin-right':
      final px = _marginLength(value);
      if (px != null) add(_Prop.marginRight, px);
    case 'margin-top':
      final px = _marginLength(value);
      if (px != null) add(_Prop.marginTop, px);
    case 'margin-bottom':
      final px = _marginLength(value);
      if (px != null) add(_Prop.marginBottom, px);
    case 'margin':
      final parts = value.split(_spaces);
      if (parts.length > 4) return;
      final px = [for (final p in parts) _marginLength(p)];
      if (px.any((p) => p == null)) return;
      final top = px[0]!;
      final right = px.length > 1 ? px[1]! : top;
      final bottom = px.length > 2 ? px[2]! : top;
      final left = px.length > 3 ? px[3]! : right;
      add(_Prop.marginTop, top);
      add(_Prop.marginRight, right);
      add(_Prop.marginBottom, bottom);
      add(_Prop.marginLeft, left);
    case 'vertical-align':
      final v = switch (value) {
        'sub' => CssVerticalAlign.sub,
        'super' => CssVerticalAlign.superscript,
        'baseline' => CssVerticalAlign.baseline,
        _ => null,
      };
      if (v != null) add(_Prop.vertical, v);
    case 'display':
      if (value == 'none') {
        add(_Prop.displayNone, true);
      } else if (!value.contains(',')) {
        add(_Prop.displayNone, false);
      }
    case 'visibility':
      if (value == 'hidden' || value == 'collapse') {
        add(_Prop.invisible, true);
      } else if (value == 'visible') {
        add(_Prop.invisible, false);
      }
  }
}

bool _isWs(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

/// Index after the string that starts at [i] (a quote): at its closing
/// quote, at an unescaped newline or at the end.
int _skipString(String s, int i) {
  final q = s.codeUnitAt(i);
  var j = i + 1;
  while (j < s.length) {
    final c = s.codeUnitAt(j);
    if (c == 0x5C) {
      j += 2;
      continue;
    }
    if (c == q) return j + 1;
    if (c == 0x0A || c == 0x0D || c == 0x0C) return j;
    j++;
  }
  return s.length;
}

/// Index after the comment that starts at [i] (`/*`).
int _skipComment(String s, int i) {
  final end = s.indexOf('*/', i + 2);
  return end < 0 ? s.length : end + 2;
}

bool _commentAt(String s, int i) =>
    i + 1 < s.length && s.codeUnitAt(i) == 0x2F && s.codeUnitAt(i + 1) == 0x2A;

/// Parses a declaration list (a rule body or a `style` attribute). Never
/// throws; keeps at most [CompanionTextLimits.maxCssDeclarationsPerRule]
/// declarations read.
List<_Decl> _parseDeclarations(String body) {
  final out = <_Decl>[];
  final seg = StringBuffer();
  var depth = 0;
  var count = 0;

  void flush() {
    final text = seg.toString();
    seg.clear();
    if (text.trim().isEmpty) return;
    count++;
    final colon = text.indexOf(':');
    if (colon <= 0) return;
    final name = text.substring(0, colon).trim().toLowerCase();
    if (name.isEmpty || name.startsWith('--')) return;
    _declare(name, text.substring(colon + 1).toLowerCase(), out);
  }

  var i = 0;
  final n = body.length;
  while (i < n && count < CompanionTextLimits.maxCssDeclarationsPerRule) {
    final c = body.codeUnitAt(i);
    if (_commentAt(body, i)) {
      i = _skipComment(body, i);
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      final end = _skipString(body, i);
      seg.write(body.substring(i, end));
      i = end;
      continue;
    }
    if (c == 0x5C) {
      seg.write(body.substring(i, i + 2 > n ? n : i + 2));
      i += 2;
      continue;
    }
    if (c == 0x28 || c == 0x7B || c == 0x5B) depth++;
    if ((c == 0x29 || c == 0x7D || c == 0x5D) && depth > 0) depth--;
    if (c == 0x3B && depth == 0) {
      flush();
      i++;
      continue;
    }
    seg.writeCharCode(c);
    i++;
  }
  if (count < CompanionTextLimits.maxCssDeclarationsPerRule) flush();
  return out;
}

// Selectors.

final class _Compound {
  _Compound(this.type, this.id, this.classes);
  final String? type;
  final String? id;
  final List<String> classes;
}

final class _Selector {
  _Selector(this.parts, this.child, this.specificity);

  /// Compounds, leftmost first.
  final List<_Compound> parts;

  /// `child[i]` is true when `parts[i]` is the parent of `parts[i + 1]`,
  /// false for a descendant.
  final List<bool> child;
  final int specificity;
}

bool _identStart(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x5F ||
    c >= 0x80 ||
    c == 0x5C;

bool _identChar(int c) =>
    _identStart(c) || (c >= 0x30 && c <= 0x39) || c == 0x2D;

bool _hex(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x46) ||
    (c >= 0x61 && c <= 0x66);

/// Reads an identifier at [i], decoding escapes; null when there is none.
(String, int)? _ident(String s, int i, {bool digitStart = false}) {
  final n = s.length;
  if (i >= n) return null;
  final first = s.codeUnitAt(i);
  if (!(_identStart(first) || (digitStart && _identChar(first)))) {
    return null;
  }
  final b = StringBuffer();
  var j = i;
  while (j < n && _identChar(s.codeUnitAt(j))) {
    final c = s.codeUnitAt(j);
    if (c != 0x5C) {
      b.writeCharCode(c);
      j++;
      continue;
    }
    j++;
    if (j >= n) return null;
    if (_hex(s.codeUnitAt(j))) {
      var k = j;
      while (k < n && k - j < 6 && _hex(s.codeUnitAt(k))) {
        k++;
      }
      final cp = int.parse(s.substring(j, k), radix: 16);
      b.writeCharCode(cp == 0 || cp > 0x10FFFF ? 0xFFFD : cp);
      j = k;
      if (j < n && _isWs(s.codeUnitAt(j))) j++;
    } else {
      b.writeCharCode(s.codeUnitAt(j));
      j++;
    }
  }
  return (b.toString(), j);
}

_Selector? _parseSelector(String s) {
  final n = s.length;
  final parts = <_Compound>[];
  final child = <bool>[];
  var ids = 0;
  var classes = 0;
  var types = 0;
  var simple = 0;
  var i = 0;
  while (i < n && _isWs(s.codeUnitAt(i))) {
    i++;
  }
  while (true) {
    // One compound selector.
    String? type;
    String? id;
    final cls = <String>[];
    var any = false;
    while (i < n) {
      final c = s.codeUnitAt(i);
      if (c == 0x2A && !any) {
        any = true;
        i++;
      } else if (c == 0x2E) {
        final r = _ident(s, i + 1);
        if (r == null) return null;
        cls.add(r.$1);
        classes++;
        any = true;
        i = r.$2;
      } else if (c == 0x23) {
        final r = _ident(s, i + 1, digitStart: true);
        if (r == null || (id != null && id != r.$1)) return null;
        if (id == null) ids++;
        id = r.$1;
        any = true;
        i = r.$2;
      } else if (_identStart(c) && !any) {
        final r = _ident(s, i);
        if (r == null) return null;
        type = r.$1.toLowerCase();
        types++;
        any = true;
        i = r.$2;
      } else {
        break;
      }
      simple++;
      if (simple > CompanionTextLimits.maxCssSimpleSelectors) return null;
    }
    if (!any) return null;
    parts.add(_Compound(type, id, cls));
    if (parts.length > CompanionTextLimits.maxCssSelectorParts) return null;
    final before = i;
    while (i < n && _isWs(s.codeUnitAt(i))) {
      i++;
    }
    if (i >= n) break;
    final spaced = i > before;
    if (s.codeUnitAt(i) == 0x3E) {
      child.add(true);
      i++;
      while (i < n && _isWs(s.codeUnitAt(i))) {
        i++;
      }
      if (i >= n) return null;
    } else if (spaced) {
      child.add(false);
    } else {
      return null;
    }
  }
  final spec =
      ids.clamp(0, 99) * 10000 +
      classes.clamp(0, 99) * 100 +
      types.clamp(0, 99);
  return _Selector(parts, child, spec);
}

List<_Selector>? _parseSelectorList(String prelude) {
  if (prelude.trim().isEmpty) return null;
  final pieces = prelude.split(',');
  if (pieces.length > CompanionTextLimits.maxCssSelectorsPerRule) return null;
  final out = <_Selector>[];
  for (final p in pieces) {
    final sel = _parseSelector(p);
    if (sel == null) return null;
    out.add(sel);
  }
  return out;
}

// Style sheets.

final class _Rule {
  _Rule(this.selectors, this.decls);
  final List<_Selector> selectors;
  final List<_Decl> decls;
}

final class _Sheet {
  final List<_Rule> rules = [];
  final List<String> imports = [];
  bool truncated = false;
  int ruleBudget = 0;
  bool sawRule = false;
  bool get full => rules.length >= ruleBudget;
}

int _skipWsAndComments(String s, int i) {
  final n = s.length;
  while (i < n) {
    final c = s.codeUnitAt(i);
    if (_isWs(c)) {
      i++;
    } else if (_commentAt(s, i)) {
      i = _skipComment(s, i);
    } else if (s.startsWith('<!--', i)) {
      i += 4;
    } else if (s.startsWith('-->', i)) {
      i += 3;
    } else {
      break;
    }
  }
  return i;
}

/// The text from [i] up to a top-level `{`, `;` or `}` (comments removed),
/// its terminator character ('' at the end) and the terminator's index.
(String, String, int) _readPrelude(String s, int i) {
  final b = StringBuffer();
  final n = s.length;
  var depth = 0;
  while (i < n) {
    final c = s.codeUnitAt(i);
    if (_commentAt(s, i)) {
      i = _skipComment(s, i);
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      final end = _skipString(s, i);
      b.write(s.substring(i, end));
      i = end;
      continue;
    }
    if (c == 0x5C) {
      b.write(s.substring(i, i + 2 > n ? n : i + 2));
      i += 2;
      continue;
    }
    if (c == 0x28 || c == 0x5B) depth++;
    if ((c == 0x29 || c == 0x5D) && depth > 0) depth--;
    if (depth == 0 && (c == 0x7B || c == 0x3B || c == 0x7D)) {
      return (b.toString(), String.fromCharCode(c), i);
    }
    b.writeCharCode(c);
    i++;
  }
  return (b.toString(), '', n);
}

/// The index of the `}` that closes the block whose body starts at [i], or
/// the end of [s].
int _skipBlock(String s, int i) {
  final n = s.length;
  var depth = 1;
  while (i < n) {
    final c = s.codeUnitAt(i);
    if (_commentAt(s, i)) {
      i = _skipComment(s, i);
      continue;
    }
    if (c == 0x22 || c == 0x27) {
      i = _skipString(s, i);
      continue;
    }
    if (c == 0x5C) {
      i += 2;
      continue;
    }
    if (c == 0x7B) depth++;
    if (c == 0x7D) {
      depth--;
      if (depth == 0) return i;
    }
    i++;
  }
  return n;
}

String? _importHref(String prelude) {
  final t = prelude.trim();
  String rest;
  String href;
  if (t.toLowerCase().startsWith('url(')) {
    final close = t.indexOf(')');
    if (close < 0) return null;
    href = t.substring(4, close).trim();
    rest = t.substring(close + 1);
    if (href.length >= 2 &&
        (href.startsWith('"') || href.startsWith("'")) &&
        href.endsWith(href[0])) {
      href = href.substring(1, href.length - 1);
    }
  } else if (t.startsWith('"') || t.startsWith("'")) {
    final end = t.indexOf(t[0], 1);
    if (end < 0) return null;
    href = t.substring(1, end);
    rest = t.substring(end + 1);
  } else {
    return null;
  }
  if (!cssMediaAccepted(rest)) return null;
  if (href.isEmpty || href.length > 1024) return null;
  return href;
}

void _parseRules(String s, int depth, _Sheet out) {
  final n = s.length;
  var i = 0;
  while (i < n && !out.full) {
    i = _skipWsAndComments(s, i);
    if (i >= n) break;
    final c = s.codeUnitAt(i);
    if (c == 0x7D) {
      i++;
      continue;
    }
    if (c == 0x40) {
      var j = i + 1;
      while (j < n &&
          (_identChar(s.codeUnitAt(j)) && s.codeUnitAt(j) != 0x5C)) {
        j++;
      }
      final name = s.substring(i + 1, j).toLowerCase();
      final (prelude, term, end) = _readPrelude(s, j);
      if (term == '{') {
        final bodyEnd = _skipBlock(s, end + 1);
        if (name == 'media' &&
            depth < CompanionTextLimits.maxCssAtRuleDepth &&
            cssMediaAccepted(prelude)) {
          _parseRules(s.substring(end + 1, bodyEnd), depth + 1, out);
        }
        out.sawRule = true;
        i = bodyEnd + 1;
      } else if (term == ';') {
        if (name == 'import' &&
            depth == 0 &&
            !out.sawRule &&
            out.imports.length < CompanionTextLimits.maxCssImportsPerSheet) {
          final href = _importHref(prelude);
          if (href != null) out.imports.add(href);
        }
        i = end + 1;
      } else {
        i = end;
      }
      continue;
    }
    final (prelude, term, end) = _readPrelude(s, i);
    if (term != '{') {
      i = term == ';' ? end + 1 : end;
      continue;
    }
    final bodyEnd = _skipBlock(s, end + 1);
    i = bodyEnd + 1;
    out.sawRule = true;
    final selectors = _parseSelectorList(prelude);
    if (selectors == null) continue;
    final decls = _parseDeclarations(s.substring(end + 1, bodyEnd));
    if (decls.isEmpty) continue;
    out.rules.add(_Rule(selectors, decls));
  }
  if (out.full && i < n) out.truncated = true;
}

_Sheet _parseSheet(String text, int ruleBudget) {
  final sheet = _Sheet()..ruleBudget = ruleBudget;
  try {
    _parseRules(text, 0, sheet);
  } on Object {
    // Defensive: the parser is written never to throw; keep what was read.
    sheet.truncated = true;
  }
  return sheet;
}

// Matching and the cascade.

final class _Entry {
  _Entry(this.rule, this.ruleIndex, this.selector);
  final _Rule rule;
  final int ruleIndex;
  final _Selector selector;
}

final class _Cascade {
  bool? italic;
  bool? bold;
  CssAlign? align;
  double? indent;
  double? marginLeft;
  double? marginRight;
  double? marginTop;
  double? marginBottom;
  CssVerticalAlign? vertical;
  bool? displayNone;
  bool? invisible;

  void apply(_Decl d) {
    switch (d.prop) {
      case _Prop.italic:
        italic = d.value as bool;
      case _Prop.bold:
        bold = d.value as bool;
      case _Prop.align:
        align = d.value as CssAlign;
      case _Prop.indent:
        indent = d.value as double;
      case _Prop.marginLeft:
        marginLeft = d.value as double;
      case _Prop.marginRight:
        marginRight = d.value as double;
      case _Prop.marginTop:
        marginTop = d.value as double;
      case _Prop.marginBottom:
        marginBottom = d.value as double;
      case _Prop.vertical:
        vertical = d.value as CssVerticalAlign;
      case _Prop.displayNone:
        displayNone = d.value as bool;
      case _Prop.invisible:
        invisible = d.value as bool;
    }
  }
}

int _steps(double px, int stepPixels, int max) {
  if (px <= 0) return 0;
  final n = (px / stepPixels).round();
  return n > max ? max : n;
}

/// The rules of one document, indexed for matching. Obtain one from
/// [CssBook.indexFor] or [CssStyleIndex.parse].
final class CssStyleIndex {
  CssStyleIndex._(List<_Rule> rules) {
    for (var r = 0; r < rules.length; r++) {
      for (final sel in rules[r].selectors) {
        final e = _Entry(rules[r], r, sel);
        final last = sel.parts.last;
        if (last.id != null) {
          (_byId[last.id!] ??= []).add(e);
        } else if (last.classes.isNotEmpty) {
          (_byClass[last.classes.first] ??= []).add(e);
        } else if (last.type != null) {
          (_byType[last.type!] ??= []).add(e);
        } else {
          _universal.add(e);
        }
      }
    }
  }

  /// A one-sheet index of [css], for tests and tools. Never throws.
  factory CssStyleIndex.parse(String css) => CssStyleIndex._([
    ..._parseSheet(css, CompanionTextLimits.maxCssRulesPerBook).rules,
  ]);

  final Map<String, List<_Entry>> _byId = {};
  final Map<String, List<_Entry>> _byClass = {};
  final Map<String, List<_Entry>> _byType = {};
  final List<_Entry> _universal = [];
  int _steps0 = 0;
  bool _exhausted = false;

  /// True once the current chapter spent
  /// [CompanionTextLimits.maxCssMatchSteps]; the caller then converts the
  /// chapter without styles.
  bool get exhausted => _exhausted;

  /// Starts a chapter: resets the step budget.
  void beginChapter() {
    _steps0 = 0;
    _exhausted = false;
  }

  /// Charges [n] steps (used for `style` attributes read).
  void charge(int n) {
    _steps0 += n;
    if (_steps0 > CompanionTextLimits.maxCssMatchSteps) _exhausted = true;
  }

  bool _matchCompound(_Compound c, CssElement e) {
    if (c.type != null && c.type != e.name) return false;
    if (c.id != null && c.id != e.id) return false;
    for (final k in c.classes) {
      if (!e.classes.contains(k)) return false;
    }
    return true;
  }

  /// Whether `sel.parts[0..part]` matches with `parts[part]` on the element
  /// at [anc] in [chain] (the last of [chain] is the element itself).
  bool _matchFrom(_Selector sel, int part, List<CssElement> chain, int anc) {
    if (_exhausted) return false;
    charge(1);
    if (!_matchCompound(sel.parts[part], chain[anc])) return false;
    if (part == 0) return true;
    if (sel.child[part - 1]) {
      return anc > 0 && _matchFrom(sel, part - 1, chain, anc - 1);
    }
    for (var a = anc - 1; a >= 0; a--) {
      if (_matchFrom(sel, part - 1, chain, a)) return true;
      if (_exhausted) return false;
    }
    return false;
  }

  /// The computed style of [element], whose ancestors (root first, not
  /// including the element) are [ancestors], given its parent's computed
  /// style. [inlineStyle] is the element's `style` attribute, if any.
  CssStyle resolve(
    CssElement element,
    List<CssElement> ancestors,
    CssStyle parent, {
    String? inlineStyle,
  }) {
    if (_exhausted) return parent._inherited();
    final hits = <int, int>{};
    final rulesOf = <int, _Rule>{};
    void consider(List<_Entry>? list, List<CssElement> chain) {
      if (list == null) return;
      for (final e in list) {
        charge(1);
        if (_exhausted) return;
        if (_matchFrom(
          e.selector,
          e.selector.parts.length - 1,
          chain,
          chain.length - 1,
        )) {
          final old = hits[e.ruleIndex];
          if (old == null || e.selector.specificity > old) {
            hits[e.ruleIndex] = e.selector.specificity;
          }
          rulesOf[e.ruleIndex] = e.rule;
        }
      }
    }

    if (_byId.isNotEmpty ||
        _byClass.isNotEmpty ||
        _byType.isNotEmpty ||
        _universal.isNotEmpty) {
      final chain = [...ancestors, element];
      if (element.id != null) consider(_byId[element.id!], chain);
      for (final k in element.classes) {
        consider(_byClass[k], chain);
      }
      consider(_byType[element.name], chain);
      consider(_universal, chain);
    }
    List<_Decl>? inline;
    if (inlineStyle != null && inlineStyle.isNotEmpty) {
      final text =
          inlineStyle.length > CompanionTextLimits.maxStyleAttributeChars
          ? inlineStyle.substring(0, CompanionTextLimits.maxStyleAttributeChars)
          : inlineStyle;
      charge(text.length ~/ 8 + 1);
      inline = _parseDeclarations(text);
    }
    if (_exhausted) return parent._inherited();
    if (hits.isEmpty && (inline == null || inline.isEmpty)) {
      return parent._inherited();
    }
    final order = hits.keys.toList()
      ..sort((a, b) {
        final c = hits[a]!.compareTo(hits[b]!);
        return c != 0 ? c : a.compareTo(b);
      });
    final cascade = _Cascade();
    for (final important in const [false, true]) {
      for (final r in order) {
        for (final d in rulesOf[r]!.decls) {
          if (d.important == important) cascade.apply(d);
        }
      }
      if (inline != null) {
        for (final d in inline) {
          if (d.important == important) cascade.apply(d);
        }
      }
    }
    return CssStyle(
      italic: cascade.italic ?? parent.italic,
      bold: cascade.bold ?? parent.bold,
      align: cascade.align ?? parent.align,
      indentSteps: cascade.indent == null
          ? parent.indentSteps
          : _steps(
              cascade.indent!,
              CompanionTextLimits.cssIndentStepPixels,
              CompanionTextLimits.maxCssIndentSteps,
            ),
      marginLeftSteps: _steps(
        cascade.marginLeft ?? 0,
        CompanionTextLimits.cssIndentStepPixels,
        CompanionTextLimits.maxCssIndentSteps,
      ),
      marginRightSteps: _steps(
        cascade.marginRight ?? 0,
        CompanionTextLimits.cssIndentStepPixels,
        CompanionTextLimits.maxCssIndentSteps,
      ),
      spaceBeforeSteps: _steps(
        cascade.marginTop ?? 0,
        CompanionTextLimits.cssSpacingStepPixels,
        CompanionTextLimits.maxCssSpacingSteps,
      ),
      spaceAfterSteps: _steps(
        cascade.marginBottom ?? 0,
        CompanionTextLimits.cssSpacingStepPixels,
        CompanionTextLimits.maxCssSpacingSteps,
      ),
      vertical: cascade.vertical ?? CssVerticalAlign.baseline,
      hidden: cascade.displayNone ?? false,
      invisible: cascade.invisible ?? parent.invisible,
    );
  }
}

extension on CssStyle {
  /// What a child with no matching rule gets: the inherited properties.
  CssStyle _inherited() => CssStyle(
    italic: italic,
    bold: bold,
    align: align,
    indentSteps: indentSteps,
    invisible: invisible,
  );
}

/// One place a document takes style from: a local sheet, or `<style>` text.
final class CssSource {
  /// A linked sheet at the archive path [path].
  const CssSource.link(String this.path) : text = null, base = null;

  /// The text of a `<style>` element of the document at [base].
  const CssSource.inline(String this.text, String this.base) : path = null;

  final String? path;
  final String? text;
  final String? base;
}

/// The style sheets of one book: reads and parses each local sheet once,
/// follows `@import`, keeps the per-book budgets and caches the indexes.
final class CssBook {
  /// [readSheet] returns the text of the manifest style sheet at an archive
  /// path, or null when there is none. The default reads nothing, so only
  /// `<style>` elements and `style` attributes apply (MOBI).
  CssBook({this.readSheet});

  final String? Function(String archivePath)? readSheet;

  /// Non-fatal findings, English, for logs.
  final List<String> warnings = [];

  int _bytes = 0;
  int _rules = 0;
  final Map<String, _Sheet?> _byPath = {};
  final Map<String, _Sheet?> _byText = {};
  final Map<String, int> _textIds = {};
  final Map<String, CssStyleIndex?> _indexes = {};

  void _warn(String message) {
    if (warnings.length < CompanionTextLimits.maxEpubWarnings) {
      warnings.add(message);
    }
  }

  _Sheet? _parseText(String text, String label) {
    if (text.length > CompanionTextLimits.maxStylesheetBytes) {
      _warn('$label: style sheet over the size limit; ignored');
      return null;
    }
    if (_bytes + text.length > CompanionTextLimits.maxCssBytesPerBook) {
      _warn('$label: too much CSS in the book; sheet ignored');
      return null;
    }
    final room = CompanionTextLimits.maxCssRulesPerBook - _rules;
    if (room <= 0) {
      _warn('$label: too many CSS rules in the book; sheet ignored');
      return null;
    }
    _bytes += text.length;
    final sheet = _parseSheet(text, room);
    _rules += sheet.rules.length;
    if (sheet.truncated) _warn('$label: too many rules; the rest is ignored');
    return sheet;
  }

  _Sheet? _load(String path) {
    if (_byPath.containsKey(path)) return _byPath[path];
    String? text;
    try {
      text = readSheet?.call(path);
    } on Object {
      text = null;
    }
    return _byPath[path] = text == null ? null : _parseText(text, path);
  }

  _Sheet? _inline(String text, String base) {
    if (_byText.containsKey(text)) return _byText[text];
    _textIds[text] = _textIds.length;
    return _byText[text] = _parseText(text, '$base <style>');
  }

  void _flatten(
    _Sheet sheet,
    String base,
    int depth,
    Set<String> seen,
    List<_Rule> out,
  ) {
    if (depth < CompanionTextLimits.maxCssImportDepth) {
      for (final href in sheet.imports) {
        final r = resolveEpubHref(base, href);
        final path = r.path;
        if (path == null || !seen.add(path)) continue;
        final imported = _load(path);
        if (imported != null) _flatten(imported, path, depth + 1, seen, out);
      }
    }
    out.addAll(sheet.rules);
  }

  /// The index of the rules [sources] give, in order, or null when they give
  /// none. The same sources give the same index object.
  CssStyleIndex? indexFor(List<CssSource> sources) {
    final loaded = <(_Sheet, String, String)>[];
    final key = StringBuffer();
    for (final s in sources) {
      final path = s.path;
      if (path != null) {
        final sheet = _load(path);
        if (sheet == null) continue;
        loaded.add((sheet, path, 'L$path'));
        key.write('L$path\n');
      } else {
        final base = s.base!;
        final sheet = _inline(s.text!, base);
        if (sheet == null) continue;
        loaded.add((sheet, base, 'I${_textIds[s.text!]}@$base'));
        key.write('I${_textIds[s.text!]}@$base\n');
      }
    }
    if (loaded.isEmpty) return null;
    final k = key.toString();
    if (_indexes.containsKey(k)) return _indexes[k];
    final seen = <String>{
      for (final l in loaded)
        if (l.$3.startsWith('L')) l.$2,
    };
    final rules = <_Rule>[];
    for (final (sheet, base, _) in loaded) {
      _flatten(sheet, base, 0, seen, rules);
    }
    return _indexes[k] = rules.isEmpty ? null : CssStyleIndex._(rules);
  }
}

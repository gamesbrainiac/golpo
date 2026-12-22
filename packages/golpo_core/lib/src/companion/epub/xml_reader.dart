/// A small, safe XML reader for the documents of an EPUB package
/// (add-companion-texts task 2.3; design D4 "XML parser with DTD and external
/// entities disabled and an entity-expansion cap").
///
/// What it never does, by construction:
/// * It never opens a file or a network connection: it reads a string.
/// * A DOCTYPE that has an internal subset (`<!DOCTYPE x [ ... ]>`, where
///   entities are defined) is refused with [XmlProblem.dtd]. A DOCTYPE with
///   only an external identifier (`SYSTEM` or `PUBLIC`, as the XHTML and NCX
///   documents of real books have) is skipped: the identifier is never
///   looked at, so no external subset and no parameter entity is ever
///   resolved.
/// * No entity is ever defined, so none can expand: the five predefined
///   entities, character references and a fixed table of common HTML names
///   are decoded to one short string each, and any other name stays as the
///   literal text `&name;`.
/// * Depth, element count, attribute count and total size are bounded by
///   [CompanionTextLimits].
///
/// Every failure is an [XmlException]; no other exception escapes for any
/// input.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../ingest/limits.dart';

/// Why a document was refused.
enum XmlProblem {
  /// Not well formed, or not decodable.
  malformed,

  /// A DOCTYPE with an internal subset (entity or element declarations).
  dtd,

  /// Nested deeper than [CompanionTextLimits.maxEpubXmlDepth].
  tooDeep,

  /// More elements or attributes than the limits allow, or too many bytes.
  tooLarge,
}

/// A refused document.
final class XmlException implements Exception {
  const XmlException(this.problem, this.message);

  final XmlProblem problem;
  final String message;

  @override
  String toString() => 'XmlException(${problem.name}: $message)';
}

/// A node of a parsed document.
sealed class XmlNode {
  const XmlNode();
}

/// Character data (entities decoded, CDATA included).
final class XmlText extends XmlNode {
  const XmlText(this.text);
  final String text;
}

/// An element. [name] is the local name (any namespace prefix removed) and
/// [attributes] are keyed by their qualified name as written.
final class XmlElement extends XmlNode {
  XmlElement(this.name, this.attributes);

  final String name;
  final Map<String, String> attributes;
  final List<XmlNode> children = [];

  /// The attribute whose qualified name is [name], or failing that the first
  /// one whose local name is [name] (so `type` finds `epub:type`).
  String? attr(String name) {
    final exact = attributes[name];
    if (exact != null) return exact;
    for (final e in attributes.entries) {
      final colon = e.key.indexOf(':');
      if (colon >= 0 && e.key.substring(colon + 1) == name) return e.value;
    }
    return null;
  }

  /// The child elements.
  Iterable<XmlElement> get elements => children.whereType<XmlElement>();

  /// The child elements named [local].
  Iterable<XmlElement> childrenNamed(String local) =>
      elements.where((e) => e.name == local);

  /// The first child element named [local], or null.
  XmlElement? child(String local) {
    for (final e in elements) {
      if (e.name == local) return e;
    }
    return null;
  }

  /// The first descendant (depth first, document order) named [local].
  XmlElement? descendant(String local) {
    for (final e in elements) {
      if (e.name == local) return e;
      final inner = e.descendant(local);
      if (inner != null) return inner;
    }
    return null;
  }

  /// All text below this element, concatenated.
  String get text {
    final out = StringBuffer();
    void walk(XmlElement e) {
      for (final c in e.children) {
        switch (c) {
          case XmlText(:final text):
            out.write(text);
          case XmlElement():
            walk(c);
        }
      }
    }

    walk(this);
    return out.toString();
  }
}

/// The text of [value] with runs of whitespace collapsed to one space and the
/// ends trimmed.
String collapseWhitespace(String value) =>
    value.replaceAll(RegExp(r'[\s\u00A0]+'), ' ').trim();

/// Decodes the bytes of an XML document: a byte order mark decides first
/// (UTF-8, UTF-16 either way), then strict UTF-8; text that is not UTF-8 is
/// read as Latin-1 (a stand-in for the declared single-byte encodings, which
/// are all supersets of ASCII). [warning] says when the fallback was used.
({String text, String? warning}) decodeXmlBytes(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return _utf8(Uint8List.sublistView(bytes, 3));
  }
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFE && bytes[1] == 0xFF) ||
          (bytes[0] == 0xFF && bytes[1] == 0xFE))) {
    final bigEndian = bytes[0] == 0xFE;
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add(
        bigEndian
            ? (bytes[i] << 8) | bytes[i + 1]
            : (bytes[i + 1] << 8) | bytes[i],
      );
    }
    return (text: String.fromCharCodes(units), warning: null);
  }
  return _utf8(bytes);
}

({String text, String? warning}) _utf8(Uint8List bytes) {
  try {
    return (text: utf8.decode(bytes), warning: null);
  } on FormatException {
    return (
      text: latin1.decode(bytes),
      warning: 'not valid UTF-8; read as Latin-1',
    );
  }
}

/// Parses [source] into its root element. Throws [XmlException] only.
XmlElement parseXml(String source) {
  try {
    return _Parser(source).parse();
  } on XmlException {
    rethrow;
  } on Object catch (e) {
    throw XmlException(XmlProblem.malformed, '$e');
  }
}

/// Decodes the entity and character references in [value]; unknown names stay
/// as written. Never expands anything beyond one short string per reference.
String decodeXmlEntities(String value) {
  if (!value.contains('&')) return value;
  final out = StringBuffer();
  var from = 0;
  var at = value.indexOf('&');
  while (at >= 0) {
    final semi = value.indexOf(';', at + 1);
    if (semi < 0 || semi - at > 12) {
      out.write(value.substring(from, at + 1));
      from = at + 1;
    } else {
      out.write(value.substring(from, at));
      out.write(
        _reference(value.substring(at + 1, semi)) ??
            value.substring(at, semi + 1),
      );
      from = semi + 1;
    }
    at = value.indexOf('&', from);
  }
  out.write(value.substring(from));
  return out.toString();
}

String? _reference(String name) {
  final named = _entities[name];
  if (named != null) return named;
  final m = RegExp(r'^#(?:[xX]([0-9A-Fa-f]{1,6})|([0-9]{1,7}))$')
      .firstMatch(name);
  if (m == null) return null;
  final code = m.group(1) != null
      ? int.parse(m.group(1)!, radix: 16)
      : int.parse(m.group(2)!);
  if (code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
    return '\uFFFD';
  }
  return String.fromCharCode(code);
}

const _entities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  // The HTML names that XHTML books use without declaring them.
  'nbsp': '\u00A0',
  'copy': '\u00A9',
  'reg': '\u00AE',
  'hellip': '\u2026',
  'mdash': '\u2014',
  'ndash': '\u2013',
  'lsquo': '\u2018',
  'rsquo': '\u2019',
  'ldquo': '\u201C',
  'rdquo': '\u201D',
  'laquo': '\u00AB',
  'raquo': '\u00BB',
  'middot': '\u00B7',
  'times': '\u00D7',
  'deg': '\u00B0',
  'shy': '\u00AD',
  'thinsp': '\u2009',
  'ensp': '\u2002',
  'emsp': '\u2003',
};

final class _Parser {
  _Parser(this._s) {
    if (_s.length > CompanionTextLimits.maxEpubXmlBytes) {
      throw const XmlException(XmlProblem.tooLarge, 'document too large');
    }
  }

  final String _s;
  int _i = 0;
  int _elements = 0;

  static final _name = RegExp(r'[^\s/>=<"\x27&]+');
  static final _space = RegExp(r'[ \t\r\n]+');

  XmlElement parse() {
    XmlElement? root;
    final stack = <XmlElement>[];
    while (_i < _s.length) {
      final lt = _s.indexOf('<', _i);
      if (lt < 0) {
        _text(_s.substring(_i), stack);
        _i = _s.length;
        break;
      }
      if (lt > _i) _text(_s.substring(_i, lt), stack);
      _i = lt;
      if (_s.startsWith('<!--', _i)) {
        final end = _s.indexOf('-->', _i + 4);
        if (end < 0) _bad('unterminated comment');
        _i = end + 3;
      } else if (_s.startsWith('<?', _i)) {
        final end = _s.indexOf('?>', _i + 2);
        if (end < 0) _bad('unterminated processing instruction');
        _i = end + 2;
      } else if (_s.startsWith('<![CDATA[', _i)) {
        final end = _s.indexOf(']]>', _i + 9);
        if (end < 0) _bad('unterminated CDATA');
        if (stack.isEmpty) _bad('CDATA outside the root');
        stack.last.children.add(XmlText(_s.substring(_i + 9, end)));
        _i = end + 3;
      } else if (_s.startsWith('<!', _i)) {
        if (root != null || stack.isNotEmpty) {
          _bad('declaration inside content');
        }
        _doctype();
      } else if (_s.startsWith('</', _i)) {
        _i += 2;
        final name = _readName();
        _skipSpace();
        if (_i >= _s.length || _s[_i] != '>') _bad('bad end tag');
        _i++;
        if (stack.isEmpty || stack.last.name != _local(name)) {
          _bad('mismatched end tag');
        }
        stack.removeLast();
      } else {
        final (element, selfClosing) = _startTag();
        if (stack.isEmpty) {
          if (root != null) _bad('more than one root element');
          root = element;
        } else {
          stack.last.children.add(element);
        }
        if (!selfClosing) {
          if (stack.length >= CompanionTextLimits.maxEpubXmlDepth) {
            throw const XmlException(XmlProblem.tooDeep, 'nested too deep');
          }
          stack.add(element);
        }
      }
    }
    if (root == null) _bad('no root element');
    if (stack.isNotEmpty) _bad('document is not complete');
    return root;
  }

  Never _bad(String message) =>
      throw XmlException(XmlProblem.malformed, message);

  void _text(String raw, List<XmlElement> stack) {
    if (stack.isEmpty) {
      if (raw.trim().isNotEmpty) _bad('text outside the root element');
      return;
    }
    stack.last.children.add(XmlText(decodeXmlEntities(raw)));
  }

  /// Skips a DOCTYPE with no internal subset; refuses one with a subset.
  void _doctype() {
    if (!_s.startsWith('<!DOCTYPE', _i)) _bad('unknown declaration');
    var j = _i + 9;
    String? quote;
    while (j < _s.length) {
      final c = _s[j];
      if (quote != null) {
        if (c == quote) quote = null;
      } else if (c == '"' || c == "'") {
        quote = c;
      } else if (c == '[') {
        throw const XmlException(
          XmlProblem.dtd,
          'a DOCTYPE with an internal subset is not allowed',
        );
      } else if (c == '>') {
        _i = j + 1;
        return;
      }
      j++;
    }
    _bad('unterminated DOCTYPE');
  }

  String _readName() {
    final m = _name.matchAsPrefix(_s, _i);
    if (m == null) _bad('bad name');
    _i = m.end;
    return m.group(0)!;
  }

  void _skipSpace() {
    final m = _space.matchAsPrefix(_s, _i);
    if (m != null) _i = m.end;
  }

  String _local(String qname) {
    final colon = qname.indexOf(':');
    return colon < 0 ? qname : qname.substring(colon + 1);
  }

  (XmlElement, bool) _startTag() {
    _i++; // '<'
    final qname = _readName();
    if (++_elements > CompanionTextLimits.maxEpubXmlElements) {
      throw const XmlException(XmlProblem.tooLarge, 'too many elements');
    }
    final attrs = <String, String>{};
    var selfClosing = false;
    while (true) {
      final before = _i;
      _skipSpace();
      if (_i >= _s.length) _bad('unterminated tag');
      if (_s.startsWith('/>', _i)) {
        selfClosing = true;
        _i += 2;
        break;
      }
      if (_s[_i] == '>') {
        _i++;
        break;
      }
      if (_i == before) _bad('missing space');
      final attr = _readName();
      _skipSpace();
      if (_i >= _s.length || _s[_i] != '=') _bad('attribute without value');
      _i++;
      _skipSpace();
      if (_i >= _s.length || (_s[_i] != '"' && _s[_i] != "'")) {
        _bad('unquoted attribute');
      }
      final quote = _s[_i];
      final end = _s.indexOf(quote, _i + 1);
      if (end < 0) _bad('unterminated attribute');
      final raw = _s.substring(_i + 1, end);
      if (raw.contains('<')) _bad('< in attribute');
      if (attrs.containsKey(attr)) _bad('duplicate attribute');
      if (attrs.length >= CompanionTextLimits.maxEpubXmlAttributes) {
        throw const XmlException(XmlProblem.tooLarge, 'too many attributes');
      }
      attrs[attr] = decodeXmlEntities(raw);
      _i = end + 1;
    }
    return (XmlElement(_local(qname), attrs), selfClosing);
  }
}

/// The safe XML entry point for every XML document of a companion text
/// (add-companion-texts design D4 "XML parser with DTD and external entities
/// disabled and an entity-expansion cap"; owner decision of 2026-12-22 in
/// `openspec/config.yaml`: parsed with the pure-Dart `xml` package).
///
/// It is a thin, configured wrapper around the event (pull) parser of
/// `package:xml`, which builds the small tree below while counting, so the
/// limits apply during parsing, not after a full tree exists:
/// * The input is a string and the package does no I/O: no file, no network
///   connection, no external DTD subset and no external entity can be
///   loaded.
/// * A DOCTYPE that has an internal subset (`<!DOCTYPE x [ ... ]>`, the only
///   place entities can be defined, an empty `[]` included) is refused with
///   [XmlProblem.dtd]. The package reports the subset as an uninterpreted
///   string; it is never read. A DOCTYPE with only an external identifier
///   (`SYSTEM` or `PUBLIC`, as NCX and XHTML 1.1 documents have) is skipped:
///   the identifier is never looked at.
/// * References are decoded by [companionEntityMapping]: the five XML names,
///   the fixed HTML5 table built into the package, and character references
///   (NUL, surrogates and values past U+10FFFF become U+FFFD). An entity
///   declared in the document is never honoured, so nothing expands beyond
///   one short fixed string per reference; any other name stays as the
///   literal text `&name;`.
/// * Characters, depth, element count and attributes per element are bounded
///   by [XmlLimits].
///
/// Strict parsing ([parseXml]) refuses what is not well formed (mismatched or
/// unclosed tags, duplicate attributes, text or a second element outside the
/// root, a DOCTYPE after the root). [parseXmlRecovering] is the bounded,
/// HTML-tolerant mode for content documents (design D4 "an HTML5-tolerant
/// parser for content documents").
///
/// Every failure is an [XmlException]; no other exception escapes for any
/// input.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart'
    as pkg
    show
        XmlAttributeType,
        XmlDefaultEntityMapping,
        XmlEntityMapping,
        XmlException;
import 'package:xml/xml_events.dart' as ev;

import '../ingest/limits.dart';

/// Why a document was refused.
enum XmlProblem {
  /// Not well formed, or not decodable.
  malformed,

  /// A DOCTYPE with an internal subset (entity or element declarations).
  dtd,

  /// Nested deeper than the limit.
  tooDeep,

  /// More elements or attributes than the limits allow, or too many
  /// characters.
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

/// The bounds of one parse.
final class XmlLimits {
  const XmlLimits({
    required this.maxChars,
    required this.maxDepth,
    required this.maxElements,
    required this.maxAttributes,
  });

  /// Container, package, navigation and NCX documents.
  static const epubPackage = XmlLimits(
    maxChars: CompanionTextLimits.maxEpubXmlBytes,
    maxDepth: CompanionTextLimits.maxEpubXmlDepth,
    maxElements: CompanionTextLimits.maxEpubXmlElements,
    maxAttributes: CompanionTextLimits.maxEpubXmlAttributes,
  );

  /// Content (XHTML) documents.
  static const xhtml = XmlLimits(
    maxChars: CompanionTextLimits.maxXhtmlDocumentBytes,
    maxDepth: CompanionTextLimits.maxXhtmlDepth,
    maxElements: CompanionTextLimits.maxXhtmlElements,
    maxAttributes: CompanionTextLimits.maxEpubXmlAttributes,
  );

  final int maxChars;
  final int maxDepth;
  final int maxElements;
  final int maxAttributes;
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
  XmlElement(this.name, this.attributes, [this.qualifiedName = '']);

  final String name;
  final Map<String, String> attributes;

  /// The name as written, with its prefix.
  final String qualifiedName;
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

  /// The value of the first prefixed attribute whose local name is [local]
  /// (`epub:type` for `type`), ignoring an unprefixed one.
  String? prefixedAttr(String local) {
    for (final e in attributes.entries) {
      final colon = e.key.indexOf(':');
      if (colon >= 0 && e.key.substring(colon + 1) == local) return e.value;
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

/// The only entity decoding companion text XML gets: the five XML names and
/// the HTML5 named character references from the fixed table built into
/// `package:xml` (so `&nbsp;` and `&mdash;` in undeclared XHTML work), plus
/// character references. Unknown names return null, which leaves them as
/// written. Entities a document declares are never consulted.
final class CompanionEntityMapping extends pkg.XmlEntityMapping {
  const CompanionEntityMapping();

  static const _named = pkg.XmlDefaultEntityMapping.html5();

  @override
  String? decodeEntity(String input) {
    if (input.length > 1 && input.codeUnitAt(0) == 0x23) {
      final hex = input.length > 2 && (input[1] == 'x' || input[1] == 'X');
      final digits = input.substring(hex ? 2 : 1);
      if (digits.isEmpty ||
          digits.length > (hex ? 6 : 7) ||
          !RegExp(hex ? r'^[0-9A-Fa-f]+$' : r'^[0-9]+$').hasMatch(digits)) {
        return null;
      }
      final code = int.parse(digits, radix: hex ? 16 : 10);
      if (code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
        return '\uFFFD';
      }
      return String.fromCharCode(code);
    }
    return _named.entities[input];
  }

  @override
  String encodeText(String input) => _named.encodeText(input);

  @override
  String encodeAttributeValue(String input, pkg.XmlAttributeType type) =>
      _named.encodeAttributeValue(input, type);
}

/// The mapping every parse here uses.
const companionEntityMapping = CompanionEntityMapping();

/// Decodes the entity and character references in [value] the way the
/// parser does; unknown names stay as written.
String decodeXmlEntities(String value) => companionEntityMapping.decode(value);

/// Parses [source] strictly into its root element. Throws [XmlException]
/// only.
XmlElement parseXml(
  String source, {
  XmlLimits limits = XmlLimits.epubPackage,
}) => _run(() => _Builder(limits, recover: false).build(source));

/// Parses [source] tolerantly: a lexical error skips one character, an end
/// tag closes the innermost open element of its name (or is ignored), HTML
/// void elements need no end tag, unclosed elements close at the end, and
/// content after the root joins it. A DOCTYPE with an internal subset is
/// still refused, and the limits still hold; more than
/// [CompanionTextLimits.maxXmlRecoveryErrors] lexical errors, or a document
/// over [CompanionTextLimits.maxXmlRecoveryChars], is [XmlProblem.malformed].
/// [repairs] counts the errors and repairs made. Throws [XmlException] only.
({XmlElement root, int repairs}) parseXmlRecovering(
  String source, {
  XmlLimits limits = XmlLimits.xhtml,
}) => _run(() {
  final b = _Builder(limits, recover: true);
  final root = b.build(source);
  return (root: root, repairs: b.repairs);
});

T _run<T>(T Function() body) {
  try {
    return body();
  } on XmlException {
    rethrow;
  } on Object catch (e) {
    throw XmlException(XmlProblem.malformed, '$e');
  }
}

/// HTML elements that never have content, so need no end tag in recovery.
const _voidElements = {
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

final class _Builder {
  _Builder(this._limits, {required this._recover});

  final XmlLimits _limits;
  final bool _recover;
  int repairs = 0;
  int _elements = 0;

  Never _bad(String message) =>
      throw XmlException(XmlProblem.malformed, message);

  String _local(String qname) {
    final colon = qname.indexOf(':');
    return colon < 0 ? qname : qname.substring(colon + 1);
  }

  void _repair(String what) {
    if (!_recover) _bad(what);
    if (++repairs > CompanionTextLimits.maxXmlRecoveryErrors) {
      _bad('too many errors to recover ($what)');
    }
  }

  XmlElement build(String source) {
    if (source.length > _limits.maxChars) {
      throw const XmlException(XmlProblem.tooLarge, 'document too large');
    }
    if (_recover && source.length > CompanionTextLimits.maxXmlRecoveryChars) {
      _bad('document too large to recover');
    }
    XmlElement? root;
    var rootClosed = false;
    final stack = <XmlElement>[];
    final iterator = ev
        .parseEvents(source, entityMapping: companionEntityMapping)
        .iterator;
    while (true) {
      final bool more;
      try {
        more = iterator.moveNext();
      } on pkg.XmlException catch (e) {
        // The iterator has advanced past the bad character; strict mode
        // stops here.
        _repair(e.message);
        continue;
      }
      if (!more) break;
      final event = iterator.current;
      switch (event) {
        case ev.XmlDoctypeEvent():
          if (event.internalSubset != null) {
            throw const XmlException(
              XmlProblem.dtd,
              'a DOCTYPE with an internal subset is not allowed',
            );
          }
          // The external identifier is never looked at.
          if (root != null) _repair('DOCTYPE inside content');
        case ev.XmlDeclarationEvent() ||
            ev.XmlProcessingEvent() ||
            ev.XmlCommentEvent():
          break;
        case ev.XmlCDATAEvent():
          if (stack.isEmpty) {
            _repair('CDATA outside the root');
          } else {
            stack.last.children.add(XmlText(event.value));
          }
        case ev.XmlTextEvent():
          final text = event.value;
          if (stack.isEmpty) {
            if (text.trim().isNotEmpty) _repair('text outside the root');
          } else {
            stack.last.children.add(XmlText(text));
          }
        case ev.XmlStartElementEvent():
          if (++_elements > _limits.maxElements) {
            throw const XmlException(XmlProblem.tooLarge, 'too many elements');
          }
          if (event.attributes.length > _limits.maxAttributes) {
            throw const XmlException(
              XmlProblem.tooLarge,
              'too many attributes',
            );
          }
          final attrs = <String, String>{};
          for (final a in event.attributes) {
            if (attrs.containsKey(a.name)) {
              _repair('duplicate attribute');
              continue;
            }
            attrs[a.name] = a.value;
          }
          final element = XmlElement(_local(event.name), attrs, event.name);
          if (stack.isEmpty) {
            if (root == null) {
              root = element;
            } else if (_recover) {
              _repair('content after the root element');
              // Joins the root so nothing readable is lost.
              root.children.add(element);
            } else {
              _bad(rootClosed ? 'more than one root element' : 'bad nesting');
            }
          } else {
            stack.last.children.add(element);
          }
          final empty =
              event.isSelfClosing ||
              (_recover && _voidElements.contains(element.name));
          if (!empty) {
            if (stack.length >= _limits.maxDepth) {
              throw const XmlException(XmlProblem.tooDeep, 'nested too deep');
            }
            if (stack.isEmpty && root != element) {
              // A recovered element after the root nests under it.
              stack.add(root!);
            }
            stack.add(element);
          }
        case ev.XmlEndElementEvent():
          if (stack.isNotEmpty && stack.last.qualifiedName == event.name) {
            stack.removeLast();
            if (stack.isEmpty) rootClosed = true;
            break;
          }
          if (!_recover) _bad('mismatched end tag');
          final at = stack.lastIndexWhere((e) => e.qualifiedName == event.name);
          if (at < 0) {
            if (!_voidElements.contains(_local(event.name))) {
              _repair('stray end tag');
            }
          } else {
            _repair('unclosed element');
            stack.removeRange(at, stack.length);
            if (stack.isEmpty) rootClosed = true;
          }
        default:
          break;
      }
    }
    if (root == null) _bad('no root element');
    if (stack.isNotEmpty) _repair('document is not complete');
    return root;
  }
}

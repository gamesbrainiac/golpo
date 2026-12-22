/// Deterministic JSON encoding and strict decoding of the per-chapter text
/// cache (add-companion-texts design D7). Pure Dart: no file access.
library;

import 'dart:convert';

import '../ingest/limits.dart';
import 'text_model.dart';

/// Version of the JSON layout itself (not of the converter). A cache with a
/// different layout is rebuilt like one from another converter version.
/// Format 2 (task 2.25) adds block layout; a format 1 cache is rebuilt.
const int textCacheFormat = 2;

/// A cache file that does not decode: [message] says where and why, for
/// logs. Decoding throws only this type.
final class TextCacheFormatException implements Exception {
  const TextCacheFormatException(this.message);

  final String message;

  @override
  String toString() => 'TextCacheFormatException: $message';
}

/// The manifest as stable JSON bytes: keys in a fixed order, no whitespace.
List<int> encodeTextManifest(TextManifest manifest) => utf8.encode(
  jsonEncode(<String, Object?>{
    'format': textCacheFormat,
    'converterVersion': manifest.converterVersion,
    if (manifest.title != null) 'title': manifest.title,
    if (manifest.language != null) 'language': manifest.language,
    'chapters': [
      for (final c in manifest.chapters)
        <String, Object?>{'id': c.id, 'title': c.title, 'blocks': c.blockCount},
    ],
  }),
);

/// One chapter as stable JSON bytes.
List<int> encodeTextChapter(TextChapter chapter) => utf8.encode(
  jsonEncode(<String, Object?>{
    'id': chapter.id,
    'title': chapter.title,
    'blocks': [for (final b in chapter.blocks) _encodeBlock(b)],
  }),
);

Map<String, Object?> _encodeBlock(TextBlock b) {
  final m = <String, Object?>{};
  switch (b) {
    case ParagraphBlock():
      m['t'] = 'p';
      m['s'] = _encodeSpans(b.spans);
    case HeadingBlock():
      m['t'] = 'h';
      m['level'] = b.level;
      m['s'] = _encodeSpans(b.spans);
    case BlockQuoteBlock():
      m['t'] = 'quote';
      m['b'] = [for (final c in b.blocks) _encodeBlock(c)];
    case ListBlock():
      m['t'] = 'list';
      m['ordered'] = b.ordered;
      m['start'] = b.start;
      m['items'] = [
        for (final i in b.items) [for (final c in i.blocks) _encodeBlock(c)],
      ];
    case PreformattedBlock():
      m['t'] = 'pre';
      m['x'] = b.text;
    case HorizontalRuleBlock():
      m['t'] = 'hr';
    case TextImageBlock():
      m['t'] = 'img';
      m['src'] = b.path;
      m['alt'] = b.altText;
      if (b.width != null) m['w'] = b.width;
      if (b.height != null) m['h'] = b.height;
    case TableBlock():
      m['t'] = 'table';
      m['rows'] = [
        for (final r in b.rows)
          [
            for (final c in r)
              <String, Object?>{'th': c.header, 's': _encodeSpans(c.spans)},
          ],
      ];
  }
  if (b.anchorIds.isNotEmpty) m['a'] = b.anchorIds;
  final l = b.layout;
  if (l.alignment != null) m['al'] = l.alignment!.code;
  if (l.indentSteps != 0) m['in'] = l.indentSteps;
  if (l.marginStartSteps != 0) m['ms'] = l.marginStartSteps;
  if (l.marginEndSteps != 0) m['me'] = l.marginEndSteps;
  if (l.spacingBeforeSteps != 0) m['sb'] = l.spacingBeforeSteps;
  if (l.spacingAfterSteps != 0) m['sa'] = l.spacingAfterSteps;
  return m;
}

List<Object?> _encodeSpans(List<TextSpanNode> spans) => [
  for (final s in spans) _encodeSpan(s),
];

Map<String, Object?> _encodeSpan(TextSpanNode s) => switch (s) {
  TextRun() => {'t': 'text', 'x': s.text},
  LineBreakSpan() => {'t': 'br'},
  StyledSpan() => {'t': s.style.code, 'c': _encodeSpans(s.children)},
  LinkSpan() => {
    't': 'link',
    ..._encodeTarget(s.target),
    'c': _encodeSpans(s.children),
  },
  NoteReferenceSpan() => {
    't': 'note',
    ..._encodeTarget(s.target),
    'c': _encodeSpans(s.children),
  },
};

Map<String, Object?> _encodeTarget(TextLinkTarget t) => switch (t) {
  InternalLinkTarget() => {
    'chapter': t.chapterId,
    if (t.anchorId != null) 'anchor': t.anchorId,
  },
  ExternalLinkTarget() => {'url': t.url},
};

/// Decodes a manifest, or throws [TextCacheFormatException].
TextManifest decodeTextManifest(List<int> bytes) {
  final r = _Reader(_parse(bytes));
  final root = r.root();
  final format = r.intOf(root, 'format', min: 0);
  if (format != textCacheFormat) {
    throw TextCacheFormatException('unsupported cache format $format');
  }
  final version = r.intOf(root, 'converterVersion', min: 0);
  final title = r.optString(root, 'title');
  final language = r.optString(root, 'language');
  final list = r.listOf(
    root,
    'chapters',
    max: CompanionTextLimits.maxTextChapters,
  );
  final ids = <String>{};
  final chapters = <TextChapterRef>[];
  for (final e in list) {
    final o = r.asMap(e, 'chapter');
    final id = r.idOf(o, 'id');
    if (!ids.add(id)) {
      throw TextCacheFormatException('duplicate chapter id $id');
    }
    chapters.add(
      TextChapterRef(
        id: id,
        title: r.stringOf(o, 'title'),
        blockCount: r.intOf(
          o,
          'blocks',
          min: 0,
          max: CompanionTextLimits.maxBlocksPerChapter,
        ),
      ),
    );
  }
  return TextManifest(
    converterVersion: version,
    title: title,
    language: language,
    chapters: chapters,
  );
}

/// Decodes a chapter, or throws [TextCacheFormatException].
TextChapter decodeTextChapter(List<int> bytes) {
  final r = _Reader(_parse(bytes));
  final root = r.root();
  final id = r.idOf(root, 'id');
  final title = r.stringOf(root, 'title');
  final blocks = r.blocks(
    r.listOf(root, 'blocks', max: CompanionTextLimits.maxBlocksPerChapter),
    0,
  );
  return TextChapter(id: id, title: title, blocks: blocks);
}

Object? _parse(List<int> bytes) {
  if (bytes.length > CompanionTextLimits.maxChapterFileBytes) {
    throw const TextCacheFormatException('file too large');
  }
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw TextCacheFormatException('not valid JSON: ${e.message}');
  }
}

/// Reads decoded JSON with type and limit checks, counting nodes.
final class _Reader {
  _Reader(this._root);

  final Object? _root;
  var _nodes = 0;
  final _anchors = <String>{};

  Map<String, Object?> root() => asMap(_root, 'document');

  Map<String, Object?> asMap(Object? v, String what) {
    if (v is Map<String, Object?>) return v;
    throw TextCacheFormatException('$what is not an object');
  }

  Object? _get(Map<String, Object?> m, String key) {
    if (!m.containsKey(key)) {
      throw TextCacheFormatException('missing "$key"');
    }
    return m[key];
  }

  int intOf(Map<String, Object?> m, String key, {int min = 0, int? max}) {
    final v = _get(m, key);
    if (v is! int) throw TextCacheFormatException('"$key" is not an integer');
    if (v < min || (max != null && v > max)) {
      throw TextCacheFormatException('"$key" out of range');
    }
    return v;
  }

  bool boolOf(Map<String, Object?> m, String key) {
    final v = _get(m, key);
    if (v is! bool) throw TextCacheFormatException('"$key" is not a boolean');
    return v;
  }

  String stringOf(Map<String, Object?> m, String key) {
    final v = _get(m, key);
    return _string(v, key);
  }

  String _string(Object? v, String key) {
    if (v is! String) throw TextCacheFormatException('"$key" is not a string');
    if (v.length > CompanionTextLimits.maxTextStringChars) {
      throw TextCacheFormatException('"$key" is too long');
    }
    return v;
  }

  String? optString(Map<String, Object?> m, String key) =>
      m.containsKey(key) ? _string(m[key], key) : null;

  static final RegExp _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final RegExp _anchor = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');

  String anchorIdOf(Map<String, Object?> m, String key) {
    final v = stringOf(m, key);
    if (!_anchor.hasMatch(v)) {
      throw TextCacheFormatException('"$key" is not a valid anchor id');
    }
    return v;
  }

  String idOf(Map<String, Object?> m, String key) {
    final v = stringOf(m, key);
    if (!_id.hasMatch(v)) {
      throw TextCacheFormatException('"$key" is not a valid id');
    }
    return v;
  }

  List<Object?> listOf(Map<String, Object?> m, String key, {required int max}) {
    final v = _get(m, key);
    if (v is! List<Object?>) {
      throw TextCacheFormatException('"$key" is not a list');
    }
    if (v.length > max) throw TextCacheFormatException('"$key" has too many');
    return v;
  }

  void _count() {
    if (++_nodes > CompanionTextLimits.maxNodesPerChapter) {
      throw const TextCacheFormatException('too many nodes');
    }
  }

  List<TextBlock> blocks(List<Object?> list, int depth) {
    if (depth > CompanionTextLimits.maxBlockNesting) {
      throw const TextCacheFormatException('blocks nested too deep');
    }
    return [for (final e in list) _block(asMap(e, 'block'), depth)];
  }

  List<String> _anchorIds(Map<String, Object?> m) {
    if (!m.containsKey('a')) return const [];
    final v = m['a'];
    if (v is! List<Object?> ||
        v.length > CompanionTextLimits.maxAnchorsPerBlock) {
      throw const TextCacheFormatException('"a" is not a short list');
    }
    final out = <String>[];
    for (final e in v) {
      if (e is! String || !_anchor.hasMatch(e)) {
        throw const TextCacheFormatException('invalid anchor id');
      }
      if (!_anchors.add(e)) {
        throw TextCacheFormatException('duplicate anchor $e');
      }
      out.add(e);
    }
    return out;
  }

  /// Layout keys are optional; an out-of-range number is clamped (a
  /// tampered file cannot push text off screen), a wrong type or an unknown
  /// alignment code is a format error.
  BlockLayout _layout(Map<String, Object?> m) {
    int steps(String key) {
      if (!m.containsKey(key)) return 0;
      final v = m[key];
      if (v is! int) throw TextCacheFormatException('"$key" is not an integer');
      return v;
    }

    BlockAlignment? alignment;
    if (m.containsKey('al')) {
      final code = m['al'];
      alignment = BlockAlignment.values
          .where((a) => a.code == code)
          .cast<BlockAlignment?>()
          .firstOrNull;
      if (alignment == null) {
        throw const TextCacheFormatException('unknown alignment');
      }
    }
    return BlockLayout(
      alignment: alignment,
      indentSteps: steps('in'),
      marginStartSteps: steps('ms'),
      marginEndSteps: steps('me'),
      spacingBeforeSteps: steps('sb'),
      spacingAfterSteps: steps('sa'),
    );
  }

  TextBlock _block(Map<String, Object?> m, int depth) {
    _count();
    final type = stringOf(m, 't');
    final anchors = _anchorIds(m);
    final layout = _layout(m);
    switch (type) {
      case 'p':
        return ParagraphBlock(
          _spans(m, 's', 0),
          anchorIds: anchors,
          layout: layout,
        );
      case 'h':
        return HeadingBlock(
          intOf(m, 'level', min: 1, max: 6),
          _spans(m, 's', 0),
          anchorIds: anchors,
          layout: layout,
        );
      case 'quote':
        return BlockQuoteBlock(
          blocks(
            listOf(m, 'b', max: CompanionTextLimits.maxBlocksPerChapter),
            depth + 1,
          ),
          anchorIds: anchors,
          layout: layout,
        );
      case 'list':
        final items = listOf(
          m,
          'items',
          max: CompanionTextLimits.maxBlocksPerChapter,
        );
        return ListBlock(
          ordered: boolOf(m, 'ordered'),
          start: intOf(m, 'start', min: 0, max: 1 << 30),
          items: [
            for (final i in items)
              TextListItem(
                blocks(
                  i is List<Object?>
                      ? i
                      : throw const TextCacheFormatException(
                          'list item is not a list',
                        ),
                  depth + 1,
                ),
              ),
          ],
          anchorIds: anchors,
          layout: layout,
        );
      case 'pre':
        return PreformattedBlock(
          stringOf(m, 'x'),
          anchorIds: anchors,
          layout: layout,
        );
      case 'hr':
        return HorizontalRuleBlock(anchorIds: anchors, layout: layout);
      case 'img':
        final src = stringOf(m, 'src');
        if (!TextImageBlock.isSafePath(src)) {
          throw const TextCacheFormatException('unsafe image path');
        }
        return TextImageBlock(
          path: src,
          altText: stringOf(m, 'alt'),
          width: m.containsKey('w')
              ? intOf(m, 'w', min: 1, max: 1 << 20)
              : null,
          height: m.containsKey('h')
              ? intOf(m, 'h', min: 1, max: 1 << 20)
              : null,
          anchorIds: anchors,
          layout: layout,
        );
      case 'table':
        return _table(m, anchors, layout);
      default:
        throw TextCacheFormatException('unknown block type "$type"');
    }
  }

  TextBlock _table(
    Map<String, Object?> m,
    List<String> anchors,
    BlockLayout layout,
  ) {
    final rows = listOf(m, 'rows', max: CompanionTextLimits.maxTableRows);
    return TableBlock(
      [
        for (final r in rows)
          [
            for (final c
                in r is List<Object?> &&
                        r.length <= CompanionTextLimits.maxTableColumns
                    ? r
                    : throw const TextCacheFormatException('invalid table row'))
              _cell(asMap(c, 'cell')),
          ],
      ],
      anchorIds: anchors,
      layout: layout,
    );
  }

  TextTableCell _cell(Map<String, Object?> m) {
    _count();
    return TextTableCell(_spans(m, 's', 0), header: boolOf(m, 'th'));
  }

  List<TextSpanNode> _spans(Map<String, Object?> m, String key, int depth) {
    if (depth > CompanionTextLimits.maxSpanNesting) {
      throw const TextCacheFormatException('spans nested too deep');
    }
    final list = listOf(m, key, max: CompanionTextLimits.maxSpansPerList);
    return [for (final e in list) _span(asMap(e, 'span'), depth)];
  }

  TextSpanNode _span(Map<String, Object?> m, int depth) {
    _count();
    final type = stringOf(m, 't');
    switch (type) {
      case 'text':
        return TextRun(stringOf(m, 'x'));
      case 'br':
        return const LineBreakSpan();
      case 'em' || 'strong' || 'sup' || 'sub':
        final style = TextSpanStyle.values.firstWhere((s) => s.code == type);
        return StyledSpan(style, _spans(m, 'c', depth + 1));
      case 'link':
        final target = _target(m);
        return LinkSpan(target, _spans(m, 'c', depth + 1));
      case 'note':
        final target = _target(m);
        if (target is! InternalLinkTarget) {
          throw const TextCacheFormatException('note target must be internal');
        }
        return NoteReferenceSpan(target, _spans(m, 'c', depth + 1));
      default:
        throw TextCacheFormatException('unknown span type "$type"');
    }
  }

  TextLinkTarget _target(Map<String, Object?> m) {
    if (m.containsKey('url')) {
      if (m.containsKey('chapter') || m.containsKey('anchor')) {
        throw const TextCacheFormatException('link has two targets');
      }
      return ExternalLinkTarget(stringOf(m, 'url'));
    }
    return InternalLinkTarget(
      idOf(m, 'chapter'),
      m.containsKey('anchor') ? anchorIdOf(m, 'anchor') : null,
    );
  }
}

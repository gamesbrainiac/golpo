/// The EPUB package reader (add-companion-texts task 2.3; design D4): the
/// container, the package document, manifest, spine, and the table of
/// contents from the navigation document or NCX with a spine fallback.
///
/// It reads only files the archive guard staged ([EpubArchiveStaged]), only
/// through the given file system, and parses them with the configured
/// `package:xml` entry point of `xml_reader.dart` (no DTD, no external
/// entity). It converts no content
/// document (task 2.4) and extracts no image (task 2.5). It never throws for
/// file content: a package that cannot be used is an [EpubPackageRefused].
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../ingest/epub_archive_guard.dart';
import '../ingest/limits.dart';
import 'epub_package.dart';
import 'xml_reader.dart';

const _opfMediaType = 'application/oebps-package+xml';
const _xhtmlTypes = {'application/xhtml+xml', 'text/html'};
const _ncxType = 'application/x-dtbncx+xml';

/// Reads the package of the staged EPUB. Never throws for file content.
Future<EpubPackageResult> readEpubPackage({
  required ImportFileSystem fileSystem,
  required EpubArchiveStaged staged,
}) async {
  try {
    return await _Reader(fileSystem, staged).read();
  } on _Refuse catch (e) {
    return EpubPackageRefused(e.problem, e.detail);
  } on ImportIoException catch (e) {
    return EpubPackageRefused(EpubPackageProblem.unreadable, e.message);
  } on Object catch (e) {
    return EpubPackageRefused(EpubPackageProblem.packageMalformed, '$e');
  }
}

/// A resolved href: an archive [path] and an optional [fragment], or a
/// [problem] ("remote", "absolute", "outside", "encoding") when it cannot be
/// used.
final class EpubHref {
  const EpubHref.ok(String this.path, this.fragment) : problem = null;
  const EpubHref.bad(String this.problem) : path = null, fragment = null;

  final String? path;
  final String? fragment;
  final String? problem;
}

/// Resolves [href] against the archive path [basePath] of the document that
/// holds it: query dropped, percent-decoded, `.` and `..` normalised. A URL
/// with a scheme, an absolute path, a backslash, a control character or a
/// path that leaves the archive root is a problem, never a path.
EpubHref resolveEpubHref(String basePath, String href) {
  final hash = href.indexOf('#');
  var ref = hash < 0 ? href : href.substring(0, hash);
  String? fragment;
  if (hash >= 0) {
    fragment = _decodePercent(href.substring(hash + 1));
    if (fragment == null || fragment.isEmpty) fragment = null;
  }
  final q = ref.indexOf('?');
  if (q >= 0) ref = ref.substring(0, q);
  if (RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*:').hasMatch(ref)) {
    return const EpubHref.bad('remote');
  }
  if (ref.startsWith('/') || ref.startsWith('//')) {
    return const EpubHref.bad('absolute');
  }
  final decoded = _decodePercent(ref);
  if (decoded == null ||
      decoded.contains(r'\') ||
      decoded.codeUnits.any((c) => c < 0x20 || c == 0x7F)) {
    return const EpubHref.bad('encoding');
  }
  if (decoded.isEmpty) {
    return EpubHref.ok(basePath, fragment);
  }
  final slash = basePath.lastIndexOf('/');
  final segments = <String>[
    if (slash >= 0) ...basePath.substring(0, slash).split('/'),
  ];
  for (final seg in decoded.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (segments.isEmpty) return const EpubHref.bad('outside');
      segments.removeLast();
    } else {
      segments.add(seg);
    }
  }
  if (segments.isEmpty) return const EpubHref.bad('outside');
  return EpubHref.ok(segments.join('/'), fragment);
}

String? _decodePercent(String value) {
  if (!value.contains('%')) return value;
  final bytes = <int>[];
  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (c == '%') {
      if (i + 2 >= value.length) return null;
      final hex = value.substring(i + 1, i + 3);
      final n = int.tryParse(hex, radix: 16);
      if (n == null || hex.length != 2) return null;
      bytes.add(n);
      i += 2;
    } else {
      bytes.addAll(utf8.encode(c));
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return null;
  }
}

/// Up to [max] bytes of the staged [file]; null when it is larger than
/// [max] and [prefix] is false. Throws [ImportIoException] when it is
/// missing or cannot be read.
Future<Uint8List?> readStagedEpubFile(
  ImportFileSystem fs,
  StagedEpubFile file,
  int max, {
  bool prefix = false,
}) async {
  final info = await fs.stat(file.path);
  if (info == null || !info.isFile) {
    throw ImportIoException(
      ImportIoErrorKind.notFound,
      '${file.name} is missing',
    );
  }
  if (info.sizeBytes > max && !prefix) return null;
  final length = info.sizeBytes < max ? info.sizeBytes : max;
  final reader = await fs.openRead(file.path);
  try {
    final out = Uint8List(length);
    var filled = 0;
    while (filled < length) {
      final chunk = Uint8List(length - filled);
      final n = await reader.readInto(chunk, chunk.length);
      if (n <= 0) break;
      out.setRange(filled, filled + n, chunk);
      filled += n;
    }
    return Uint8List.sublistView(out, 0, filled);
  } finally {
    try {
      await reader.close();
    } on Object {
      // Best effort.
    }
  }
}

final class _Refuse implements Exception {
  const _Refuse(this.problem, this.detail);
  final EpubPackageProblem problem;
  final String detail;
}

final class _Reader {
  _Reader(this._fs, EpubArchiveStaged staged)
    : _files = {for (final f in staged.files) f.name: f};

  final ImportFileSystem _fs;
  final Map<String, StagedEpubFile> _files;
  final List<String> _warnings = [];

  void _warn(String message) {
    if (_warnings.length < CompanionTextLimits.maxEpubWarnings) {
      _warnings.add(message);
    }
  }

  Future<EpubPackageResult> read() async {
    final container = await _xml(
      'META-INF/container.xml',
      missing: EpubPackageProblem.containerMissing,
      malformed: EpubPackageProblem.containerMalformed,
    );
    String? packagePath;
    final rootfiles = container.descendant('rootfiles');
    for (final r in rootfiles?.childrenNamed('rootfile') ?? <XmlElement>[]) {
      if (r.attr('media-type') != _opfMediaType) continue;
      final full = r.attr('full-path') ?? '';
      final href = resolveEpubHref('', full);
      if (href.path == null) {
        throw _Refuse(
          EpubPackageProblem.unsafePath,
          'package path "$full" is ${href.problem}',
        );
      }
      packagePath = href.path;
      break;
    }
    if (packagePath == null) {
      throw const _Refuse(
        EpubPackageProblem.containerMalformed,
        'the container names no package document',
      );
    }
    final opf = await _xml(
      packagePath,
      missing: EpubPackageProblem.packageMissing,
      malformed: EpubPackageProblem.packageMalformed,
    );
    if (opf.name != 'package') {
      throw _Refuse(
        EpubPackageProblem.packageMalformed,
        'root element is ${opf.name}, not package',
      );
    }
    return EpubPackageRead(await _package(packagePath, opf));
  }

  Future<XmlElement> _xml(
    String path, {
    required EpubPackageProblem missing,
    required EpubPackageProblem malformed,
  }) async {
    final file = _files[path];
    if (file == null) throw _Refuse(missing, '$path is not in the archive');
    final bytes = await _readFile(file, CompanionTextLimits.maxEpubXmlBytes);
    if (bytes == null) {
      throw _Refuse(EpubPackageProblem.overLimit, '$path is too large');
    }
    final decoded = decodeXmlBytes(bytes);
    if (decoded.warning != null) _warn('$path: ${decoded.warning}');
    try {
      return parseXml(decoded.text);
    } on XmlException catch (e) {
      throw _Refuse(switch (e.problem) {
        XmlProblem.dtd => EpubPackageProblem.xmlDeclarations,
        XmlProblem.tooLarge ||
        XmlProblem.tooDeep => EpubPackageProblem.overLimit,
        XmlProblem.malformed => malformed,
      }, '$path: ${e.message}');
    }
  }

  Future<Uint8List?> _readFile(
    StagedEpubFile file,
    int max, {
    bool prefix = false,
  }) async {
    final info = await _fs.stat(file.path);
    if (info == null || !info.isFile) {
      throw _Refuse(EpubPackageProblem.unreadable, '${file.name} is missing');
    }
    return readStagedEpubFile(_fs, file, max, prefix: prefix);
  }

  Future<EpubPackage> _package(String packagePath, XmlElement opf) async {
    final version = opf.attributes['version'] ?? '';
    final metadata = opf.child('metadata');
    final uniqueId = opf.attributes['unique-identifier'];

    String? first(String name) {
      for (final e in metadata?.childrenNamed(name) ?? <XmlElement>[]) {
        final t = _title(e.text);
        if (t.isNotEmpty) return t;
      }
      return null;
    }

    String? identifier;
    for (final e in metadata?.childrenNamed('identifier') ?? <XmlElement>[]) {
      final t = _title(e.text);
      if (t.isEmpty) continue;
      if (e.attributes['id'] == uniqueId) {
        identifier = t;
        break;
      }
      identifier ??= t;
    }
    final authors = [
      for (final e in metadata?.childrenNamed('creator') ?? <XmlElement>[])
        if (_title(e.text).isNotEmpty) _title(e.text),
    ].take(20).join(', ');

    var fixedLayout = false;
    String? coverId;
    for (final m in metadata?.childrenNamed('meta') ?? <XmlElement>[]) {
      if (m.attributes['property'] == 'rendition:layout' &&
          collapseWhitespace(m.text) == 'pre-paginated') {
        fixedLayout = true;
      }
      if (m.attributes['name'] == 'cover') coverId = m.attributes['content'];
    }

    // Manifest.
    final manifestEl = opf.child('manifest');
    final spineEl = opf.child('spine');
    if (manifestEl == null || spineEl == null) {
      throw const _Refuse(
        EpubPackageProblem.packageMalformed,
        'the package has no manifest or no spine',
      );
    }
    final items = manifestEl.childrenNamed('item').toList();
    if (items.length > CompanionTextLimits.maxEpubManifestItems) {
      throw const _Refuse(EpubPackageProblem.overLimit, 'manifest too long');
    }
    final manifest = <EpubManifestItem>[];
    final byId = <String, EpubManifestItem>{};
    for (final e in items) {
      final id = e.attributes['id'] ?? '';
      final href = e.attributes['href'] ?? '';
      if (id.isEmpty) {
        _warn('manifest item without an id');
        continue;
      }
      if (byId.containsKey(id)) {
        _warn('duplicate manifest id "$id" ignored');
        continue;
      }
      final resolved = resolveEpubHref(packagePath, href);
      String? path = resolved.path;
      if (path == null) {
        _warn('manifest item "$id": href is ${resolved.problem}');
      } else if (!_files.containsKey(path)) {
        _warn('manifest item "$id": $path is not in the archive');
        path = null;
      }
      final item = EpubManifestItem(
        id: id,
        href: href,
        mediaType: (e.attributes['media-type'] ?? '').toLowerCase(),
        properties: (e.attributes['properties'] ?? '')
            .split(RegExp(r'\s+'))
            .where((p) => p.isNotEmpty)
            .toSet(),
        path: path,
      );
      manifest.add(item);
      byId[id] = item;
    }

    // Cover.
    String? coverImagePath;
    for (final m in manifest) {
      if (m.properties.contains('cover-image') && m.path != null) {
        coverImagePath = m.path;
        break;
      }
    }
    if (coverImagePath == null && coverId != null) {
      final m = byId[coverId];
      if (m != null && m.mediaType.startsWith('image/')) {
        coverImagePath = m.path;
      }
    }

    // Spine.
    final refs = spineEl.childrenNamed('itemref').toList();
    if (refs.length > CompanionTextLimits.maxEpubSpineItems) {
      throw const _Refuse(EpubPackageProblem.overLimit, 'spine too long');
    }
    final seen = <String>{};
    final usedIds = <String>{};
    final docs = <_Doc>[];
    for (final r in refs) {
      final idref = r.attributes['idref'] ?? '';
      final item = byId[idref];
      if (item == null) {
        _warn('spine item "$idref" is not in the manifest');
        continue;
      }
      if (!seen.add(idref)) {
        _warn('spine item "$idref" listed twice; the second is ignored');
        continue;
      }
      if (!_xhtmlTypes.contains(item.mediaType)) {
        _warn('spine item "$idref" is ${item.mediaType}, not a text document');
        continue;
      }
      if (item.path == null) continue;
      docs.add(
        _Doc(
          item,
          (r.attributes['linear'] ?? 'yes').toLowerCase() != 'no',
          _chapterId(item.id, usedIds),
        ),
      );
    }
    if (docs.isEmpty) {
      throw const _Refuse(
        EpubPackageProblem.emptySpine,
        'no readable text document in the spine',
      );
    }
    final spineIndexByPath = <String, int>{};
    for (var i = 0; i < docs.length; i++) {
      spineIndexByPath.putIfAbsent(docs[i].item.path!, () => i);
    }

    // Contents: navigation document, then NCX, then the spine.
    var source = EpubContentsSource.spine;
    var entries = <_RawEntry>[];
    final navItem = manifest
        .where((m) => m.properties.contains('nav') && m.path != null)
        .firstOrNull;
    if (navItem != null) {
      entries = await _contents(navItem.path!, _navEntries);
      if (entries.isNotEmpty) source = EpubContentsSource.navigationDocument;
    }
    if (entries.isEmpty) {
      final tocId = spineEl.attributes['toc'];
      final ncx =
          (tocId == null ? null : byId[tocId]) ??
          manifest.where((m) => m.mediaType == _ncxType).firstOrNull;
      if (ncx != null && ncx.path != null) {
        entries = await _contents(ncx.path!, _ncxEntries);
        if (entries.isNotEmpty) source = EpubContentsSource.ncx;
      }
    }
    final contents = <EpubContentsEntry>[];
    for (final e in entries) {
      if (contents.length >= CompanionTextLimits.maxEpubContentsEntries) {
        _warn('contents cut at ${contents.length} entries');
        break;
      }
      final href = resolveEpubHref(e.basePath, e.href);
      final index = href.path == null ? null : spineIndexByPath[href.path];
      if (index == null) {
        _warn(
          'contents entry "${e.title}" targets "${e.href}", not a spine '
          'document; dropped',
        );
        continue;
      }
      contents.add(
        EpubContentsEntry(
          title: e.title,
          depth: e.depth,
          spineIndex: index,
          chapterId: docs[index].chapterId,
          fragment: href.fragment,
        ),
      );
    }
    if (contents.isEmpty) source = EpubContentsSource.spine;

    // Chapter titles.
    final titles = List<String?>.filled(docs.length, null);
    for (final c in contents) {
      final current = titles[c.spineIndex];
      if (current == null) titles[c.spineIndex] = c.title;
    }
    // A title for the document itself beats a title for a section in it.
    for (final c in contents.where((c) => c.fragment == null)) {
      final first = contents.firstWhere((x) => x.spineIndex == c.spineIndex);
      if (first.fragment != null) titles[c.spineIndex] = c.title;
    }
    var number = 0;
    final spine = <EpubSpineDocument>[];
    for (var i = 0; i < docs.length; i++) {
      final d = docs[i];
      if (d.linear) number++;
      var title = titles[i];
      title ??= await _probeTitle(d.item.path!);
      title ??= 'Chapter ${d.linear ? number : i + 1}';
      spine.add(
        EpubSpineDocument(
          manifestId: d.item.id,
          path: d.item.path!,
          mediaType: d.item.mediaType,
          linear: d.linear,
          chapterId: d.chapterId,
          title: title,
        ),
      );
    }
    if (contents.isEmpty) {
      for (var i = 0; i < spine.length; i++) {
        if (!spine[i].linear) continue;
        contents.add(
          EpubContentsEntry(
            title: spine[i].title,
            depth: 0,
            spineIndex: i,
            chapterId: spine[i].chapterId,
          ),
        );
      }
    }

    return EpubPackage(
      version: version,
      packagePath: packagePath,
      title: first('title'),
      language: first('language'),
      identifier: identifier,
      authors: authors,
      fixedLayout: fixedLayout,
      manifest: List.unmodifiable(manifest),
      spine: List.unmodifiable(spine),
      contents: List.unmodifiable(contents),
      contentsSource: source,
      coverImagePath: coverImagePath,
      warnings: List.unmodifiable(_warnings),
    );
  }

  /// Reads a navigation document or NCX with [extract]; a document that
  /// cannot be read or parsed is a warning and no entries.
  Future<List<_RawEntry>> _contents(
    String path,
    List<_RawEntry> Function(XmlElement root, String path) extract,
  ) async {
    try {
      final root = await _xml(
        path,
        missing: EpubPackageProblem.packageMissing,
        malformed: EpubPackageProblem.packageMalformed,
      );
      return extract(root, path);
    } on _Refuse catch (e) {
      if (e.problem == EpubPackageProblem.xmlDeclarations) rethrow;
      _warn('table of contents unusable: ${e.detail}');
      return const [];
    }
  }

  List<_RawEntry> _navEntries(XmlElement root, String path) {
    XmlElement? nav;
    void find(XmlElement e) {
      if (nav != null) return;
      if (e.name == 'nav' &&
          (e.attr('type') ?? '').split(RegExp(r'\s+')).contains('toc')) {
        nav = e;
        return;
      }
      e.elements.forEach(find);
    }

    find(root);
    final out = <_RawEntry>[];
    final top = nav?.descendant('ol');
    if (top != null) _walkList(top, 0, path, out);
    return out;
  }

  void _walkList(XmlElement ol, int depth, String path, List<_RawEntry> out) {
    for (final li in ol.childrenNamed('li')) {
      if (out.length > CompanionTextLimits.maxEpubContentsEntries) return;
      final a = li.child('a');
      if (a != null) {
        final href = a.attributes['href'];
        final title = _title(a.text);
        if (href != null && title.isNotEmpty) {
          out.add(_RawEntry(title, href, _clampDepth(depth), path));
        }
      }
      for (final inner in li.childrenNamed('ol')) {
        _walkList(inner, depth + 1, path, out);
      }
    }
  }

  List<_RawEntry> _ncxEntries(XmlElement root, String path) {
    final out = <_RawEntry>[];
    void walk(XmlElement parent, int depth) {
      for (final p in parent.childrenNamed('navPoint')) {
        if (out.length > CompanionTextLimits.maxEpubContentsEntries) return;
        final title = _title(p.child('navLabel')?.child('text')?.text ?? '');
        final src = p.child('content')?.attributes['src'];
        if (src != null && title.isNotEmpty) {
          out.add(_RawEntry(title, src, _clampDepth(depth), path));
        }
        walk(p, depth + 1);
      }
    }

    final map = root.child('navMap');
    if (map != null) walk(map, 0);
    return out;
  }

  int _clampDepth(int depth) => depth < CompanionTextLimits.maxEpubContentsDepth
      ? depth
      : CompanionTextLimits.maxEpubContentsDepth - 1;

  /// The first heading, else the `title`, of the start of a content document;
  /// null when there is none or it cannot be read.
  Future<String?> _probeTitle(String path) async {
    final file = _files[path];
    if (file == null) return null;
    try {
      final bytes = await _readFile(
        file,
        CompanionTextLimits.epubTitleProbeBytes,
        prefix: true,
      );
      if (bytes == null) return null;
      final text = decodeXmlBytes(bytes).text;
      for (final pattern in [
        RegExp(
          r'<h[1-6][^>]*>(.*?)</h[1-6]\s*>',
          caseSensitive: false,
          dotAll: true,
        ),
        RegExp(
          r'<title[^>]*>(.*?)</title\s*>',
          caseSensitive: false,
          dotAll: true,
        ),
      ]) {
        final m = pattern.firstMatch(text);
        if (m == null) continue;
        final t = _title(
          decodeXmlEntities(m.group(1)!.replaceAll(RegExp('<[^>]*>'), '')),
        );
        if (t.isNotEmpty) return t;
      }
    } on Object {
      // A title is a nicety: any failure means "Chapter N".
    }
    return null;
  }

  String _title(String raw) {
    final t = collapseWhitespace(raw);
    final runes = t.runes.toList();
    if (runes.length <= CompanionTextLimits.maxEpubTitleChars) return t;
    return String.fromCharCodes(
      runes.take(CompanionTextLimits.maxEpubTitleChars),
    ).trim();
  }

  String _chapterId(String raw, Set<String> used) {
    var base = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (base.length > 56) base = base.substring(0, 56);
    if (base.isEmpty) base = 'ch';
    var id = base;
    for (var n = 2; !used.add(id); n++) {
      id = '$base-$n';
    }
    return id;
  }
}

final class _Doc {
  const _Doc(this.item, this.linear, this.chapterId);
  final EpubManifestItem item;
  final bool linear;
  final String chapterId;
}

final class _RawEntry {
  const _RawEntry(this.title, this.href, this.depth, this.basePath);
  final String title;
  final String href;
  final int depth;
  final String basePath;
}

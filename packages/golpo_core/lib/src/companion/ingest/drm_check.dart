/// DRM detection for companion texts (add-companion-texts task 1.6; spec
/// "DRM-protected files are rejected"; design D4 and D5).
///
/// Detection only. Nothing here decrypts, unlocks or accepts a key, and no
/// path stores one: a protected book is refused with
/// [TextRefusal.drmProtected] and nothing else happens.
///
/// * EPUB: `META-INF/encryption.xml`, read from the files the
///   [EpubArchiveGuard] staged (so the guard's limits already applied), is
///   DRM unless every entry in it is font obfuscation: the IDPF algorithm
///   ([idpfFontObfuscation]) or the Adobe one ([adobeFontObfuscation])
///   applied to a font file. The file is read by a small strict scanner (no
///   DTD, no entity beyond the five predefined ones and character
///   references, so nothing expands). A file that is over
///   [CompanionTextLimits.maxEncryptionXmlBytes], not well formed or not an
///   `encryption` document is refused ([TextRefusal.unsafe] or
///   [TextRefusal.corrupt]), never treated as "no DRM". Any element the
///   scanner does not know inside the file (key material, embedded cipher
///   values) makes the book DRM.
/// * MOBI: the PalmDOC header at the start of record 0 has an encryption
///   type at byte 12; any non-zero value is DRM. Only the PalmDB header,
///   the first record-list entry and those 16 bytes are read, every offset
///   checked against the file size; a file too short for them is
///   [TextRefusal.corrupt].
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import 'epub_archive_guard.dart';
import 'limits.dart';
import 'sniff.dart' show TextRefusal;

/// The IDPF font obfuscation algorithm (EPUB OCF 3, "Font Obfuscation").
const idpfFontObfuscation = 'http://www.idpf.org/2008/embedding';

/// The Adobe font obfuscation algorithm.
const adobeFontObfuscation = 'http://ns.adobe.com/pdf/enc#RC';

/// Extensions (lower case) of the font files obfuscation may apply to. The
/// same algorithm on a chapter or an image is encryption of content, so DRM.
const obfuscatableFontExtensions = {
  'eot',
  'otf',
  'ttc',
  'ttf',
  'woff',
  'woff2',
};

/// Why a file was refused by the DRM check.
enum DrmProblem {
  /// `encryption.xml` declares something other than font obfuscation.
  epubContentEncryption(TextRefusal.drmProtected),

  /// The MOBI header has a non-zero encryption type.
  mobiEncrypted(TextRefusal.drmProtected),

  /// `encryption.xml` is over its size limit.
  encryptionFileTooLarge(TextRefusal.archiveLimits),

  /// `encryption.xml` is not well formed, uses a DTD or an unknown entity,
  /// nests too deep, is not UTF-8 or is not an `encryption` document.
  encryptionFileMalformed(TextRefusal.corrupt),

  /// A MOBI header too short or with offsets outside the file.
  mobiTruncated(TextRefusal.corrupt),

  /// The file could not be read.
  unreadable(TextRefusal.unreadable);

  const DrmProblem(this.refusal);

  /// The user-facing refusal.
  final TextRefusal refusal;
}

/// What the DRM check decided.
sealed class DrmCheckResult {
  const DrmCheckResult();
}

/// No DRM found: the book may go on.
final class DrmClear extends DrmCheckResult {
  const DrmClear();

  @override
  String toString() => 'DrmClear()';
}

/// The book is refused.
final class DrmRejected extends DrmCheckResult {
  const DrmRejected(this.problem, this.detail);

  final DrmProblem problem;

  /// English detail for logs; never shown to the user.
  final String detail;

  /// The user-facing refusal.
  TextRefusal get reason => problem.refusal;

  /// The user-facing message.
  String get message => reason.message;

  /// The localisation key of [message].
  String get messageKey => reason.messageKey;

  @override
  String toString() => 'DrmRejected(${problem.name}: $detail)';
}

/// Checks the `META-INF/encryption.xml` of an EPUB the guard staged. No such
/// file is [DrmClear]. Never throws for any file content.
Future<DrmCheckResult> checkStagedEpubDrm(
  ImportFileSystem fileSystem,
  EpubArchiveStaged staged,
) async {
  StagedEpubFile? file;
  for (final f in staged.files) {
    if (f.name == 'META-INF/encryption.xml') file = f;
  }
  if (file == null) return const DrmClear();
  ChunkReader? reader;
  try {
    final info = await fileSystem.stat(file.path);
    if (info == null || !info.isFile) {
      return const DrmRejected(DrmProblem.unreadable, 'encryption.xml missing');
    }
    if (info.sizeBytes > CompanionTextLimits.maxEncryptionXmlBytes) {
      return DrmRejected(
        DrmProblem.encryptionFileTooLarge,
        'encryption.xml is ${info.sizeBytes} bytes',
      );
    }
    reader = await fileSystem.openRead(file.path);
    final bytes = await _readExactly(reader, info.sizeBytes);
    if (bytes == null) {
      return const DrmRejected(
        DrmProblem.unreadable,
        'encryption.xml ended early',
      );
    }
    return checkEncryptionXml(bytes);
  } on ImportIoException catch (e) {
    return DrmRejected(DrmProblem.unreadable, e.message);
  } on Object catch (e) {
    return DrmRejected(DrmProblem.unreadable, '$e');
  } finally {
    await _closeQuietly(reader);
  }
}

/// Decides whether the bytes of an EPUB `encryption.xml` declare only font
/// obfuscation. Pure; never throws.
DrmCheckResult checkEncryptionXml(Uint8List bytes) {
  if (bytes.length > CompanionTextLimits.maxEncryptionXmlBytes) {
    return DrmRejected(
      DrmProblem.encryptionFileTooLarge,
      'encryption.xml is ${bytes.length} bytes',
    );
  }
  try {
    final text = utf8.decode(
      bytes.length >= 3 &&
              bytes[0] == 0xEF &&
              bytes[1] == 0xBB &&
              bytes[2] == 0xBF
          ? Uint8List.sublistView(bytes, 3)
          : bytes,
    );
    return _EncryptionScan(text).run();
  } on FormatException catch (e) {
    return DrmRejected(DrmProblem.encryptionFileMalformed, e.message);
  } on Object catch (e) {
    return DrmRejected(DrmProblem.encryptionFileMalformed, '$e');
  }
}

/// Checks the MOBI (or PalmDOC) file at [path] for an encryption type in its
/// PalmDOC header. Never throws for any file content.
Future<DrmCheckResult> checkMobiDrm(
  ImportFileSystem fileSystem,
  String path,
) async {
  ChunkReader? reader;
  try {
    final info = await fileSystem.stat(path);
    if (info == null || !info.isFile) {
      return const DrmRejected(DrmProblem.unreadable, 'file missing');
    }
    final size = info.sizeBytes;
    reader = await fileSystem.openRead(path);
    // PalmDB header (78 bytes) plus the first record-list entry (8 bytes).
    if (size < 86) {
      return DrmRejected(DrmProblem.mobiTruncated, 'only $size bytes');
    }
    final head = await _readExactly(reader, 86);
    if (head == null) {
      return const DrmRejected(DrmProblem.mobiTruncated, 'header cut off');
    }
    final data = ByteData.sublistView(head);
    final records = data.getUint16(76);
    if (records < 1) {
      return const DrmRejected(DrmProblem.mobiTruncated, 'no records');
    }
    final record0 = data.getUint32(78);
    // Record 0 follows the record list and holds at least the 16 bytes of
    // the PalmDOC header.
    if (record0 < 78 + 8 * records || record0 + 16 > size) {
      return DrmRejected(
        DrmProblem.mobiTruncated,
        'record 0 at $record0 of $size bytes',
      );
    }
    await reader.setPosition(record0);
    final palmDoc = await _readExactly(reader, 16);
    if (palmDoc == null) {
      return const DrmRejected(DrmProblem.mobiTruncated, 'record 0 cut off');
    }
    final encryption = ByteData.sublistView(palmDoc).getUint16(12);
    if (encryption != 0) {
      return DrmRejected(
        DrmProblem.mobiEncrypted,
        'encryption type $encryption',
      );
    }
    return const DrmClear();
  } on ImportIoException catch (e) {
    return DrmRejected(DrmProblem.unreadable, e.message);
  } on Object catch (e) {
    return DrmRejected(DrmProblem.unreadable, '$e');
  } finally {
    await _closeQuietly(reader);
  }
}

Future<Uint8List?> _readExactly(ChunkReader reader, int length) async {
  final out = Uint8List(length);
  var filled = 0;
  while (filled < length) {
    final chunk = Uint8List(length - filled);
    final n = await reader.readInto(chunk, chunk.length);
    if (n <= 0) return null;
    out.setRange(filled, filled + n, chunk);
    filled += n;
  }
  return out;
}

Future<void> _closeQuietly(ChunkReader? reader) async {
  try {
    await reader?.close();
  } on Object {
    // Closing a file that failed to open or read is best effort.
  }
}

/// Elements allowed inside an `EncryptedData` that do not make the book DRM.
const _benignChildren = {
  'EncryptionMethod',
  'CipherData',
  'CipherReference',
  'EncryptionProperties',
  'EncryptionProperty',
  'Compression',
};

/// One strict pass over `encryption.xml`. Throws [FormatException] for
/// anything that is not well formed; returns the verdict otherwise.
final class _EncryptionScan {
  _EncryptionScan(this._s);

  final String _s;
  int _i = 0;
  final List<String> _stack = [];
  bool _sawRoot = false;
  bool _rootClosed = false;
  String? _drm;

  // The current EncryptedData.
  bool _inData = false;
  int _dataDepth = 0;
  final List<String> _algorithms = [];
  final List<String> _uris = [];

  DrmCheckResult run() {
    while (_i < _s.length) {
      final lt = _s.indexOf('<', _i);
      if (lt < 0) {
        _text(_s.substring(_i));
        _i = _s.length;
        break;
      }
      _text(_s.substring(_i, lt));
      _i = lt;
      if (_s.startsWith('<!--', _i)) {
        final end = _s.indexOf('-->', _i + 4);
        if (end < 0) throw const FormatException('unterminated comment');
        _i = end + 3;
      } else if (_s.startsWith('<?', _i)) {
        final end = _s.indexOf('?>', _i + 2);
        if (end < 0) throw const FormatException('unterminated declaration');
        _i = end + 2;
      } else if (_s.startsWith('<![CDATA[', _i)) {
        final end = _s.indexOf(']]>', _i + 9);
        if (end < 0) throw const FormatException('unterminated CDATA');
        _text(_s.substring(_i + 9, end));
        _i = end + 3;
      } else if (_s.startsWith('<!', _i)) {
        throw const FormatException('DTD or entity declarations not allowed');
      } else if (_s.startsWith('</', _i)) {
        _endTag();
      } else {
        _startTag();
      }
    }
    if (!_sawRoot || _stack.isNotEmpty) {
      throw const FormatException('document is not complete');
    }
    final drm = _drm;
    return drm == null
        ? const DrmClear()
        : DrmRejected(DrmProblem.epubContentEncryption, drm);
  }

  void _text(String t) {
    if (t.isEmpty) return;
    if (_stack.isEmpty) {
      if (t.trim().isNotEmpty) {
        throw const FormatException('text outside the root element');
      }
      return;
    }
    _checkReferences(t);
    if (_inData && t.trim().isNotEmpty) {
      // Text in the body of an EncryptedData (for example inline key or
      // cipher data) is not a font obfuscation entry.
      _drm ??= 'unexpected text inside EncryptedData';
    }
  }

  void _checkReferences(String t) {
    var at = t.indexOf('&');
    while (at >= 0) {
      final semi = t.indexOf(';', at);
      if (semi < 0) throw const FormatException('bad reference');
      _decodeReference(t.substring(at + 1, semi));
      at = t.indexOf('&', semi + 1);
    }
  }

  String _decodeReference(String name) {
    switch (name) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
    }
    final m = RegExp(r'^#(?:x([0-9A-Fa-f]{1,6})|([0-9]{1,7}))$')
        .firstMatch(name);
    if (m == null) throw FormatException('unknown entity &$name;');
    final code = m.group(1) != null
        ? int.parse(m.group(1)!, radix: 16)
        : int.parse(m.group(2)!);
    if (code == 0 || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) {
      throw const FormatException('bad character reference');
    }
    return String.fromCharCode(code);
  }

  static final _name = RegExp(
    r'[A-Za-z_][A-Za-z0-9_.\-]*(?::[A-Za-z_][A-Za-z0-9_.\-]*)?',
  );
  static final _space = RegExp(r'[ \t\r\n]+');

  String _readName() {
    final m = _name.matchAsPrefix(_s, _i);
    if (m == null) throw const FormatException('bad name');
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

  void _startTag() {
    _i++; // '<'
    final qname = _readName();
    final attrs = <String, String>{};
    var selfClosing = false;
    while (true) {
      final before = _i;
      _skipSpace();
      if (_i >= _s.length) throw const FormatException('unterminated tag');
      if (_s.startsWith('/>', _i)) {
        selfClosing = true;
        _i += 2;
        break;
      }
      if (_s[_i] == '>') {
        _i++;
        break;
      }
      if (_i == before) throw const FormatException('missing space');
      final attr = _readName();
      _skipSpace();
      if (_i >= _s.length || _s[_i] != '=') {
        throw const FormatException('attribute without value');
      }
      _i++;
      _skipSpace();
      if (_i >= _s.length || (_s[_i] != '"' && _s[_i] != "'")) {
        throw const FormatException('unquoted attribute');
      }
      final quote = _s[_i];
      final end = _s.indexOf(quote, _i + 1);
      if (end < 0) throw const FormatException('unterminated attribute');
      final raw = _s.substring(_i + 1, end);
      if (raw.contains('<')) throw const FormatException('< in attribute');
      if (attrs.containsKey(attr)) {
        throw const FormatException('duplicate attribute');
      }
      attrs[attr] = _decodeAttribute(raw);
      _i = end + 1;
    }
    _open(_local(qname), qname, attrs);
    if (selfClosing) {
      _close(qname);
    }
  }

  String _decodeAttribute(String raw) {
    if (!raw.contains('&')) return raw;
    final out = StringBuffer();
    var from = 0;
    var at = raw.indexOf('&');
    while (at >= 0) {
      out.write(raw.substring(from, at));
      final semi = raw.indexOf(';', at);
      if (semi < 0) throw const FormatException('bad reference');
      out.write(_decodeReference(raw.substring(at + 1, semi)));
      from = semi + 1;
      at = raw.indexOf('&', from);
    }
    out.write(raw.substring(from));
    return out.toString();
  }

  void _endTag() {
    _i += 2;
    final qname = _readName();
    _skipSpace();
    if (_i >= _s.length || _s[_i] != '>') {
      throw const FormatException('bad end tag');
    }
    _i++;
    _close(qname);
  }

  void _open(String local, String qname, Map<String, String> attrs) {
    if (_rootClosed) throw const FormatException('content after the root');
    if (_stack.length >= CompanionTextLimits.maxEncryptionXmlDepth) {
      throw const FormatException('nested too deep');
    }
    if (!_sawRoot) {
      if (local != 'encryption') {
        throw FormatException('root element is $local, not encryption');
      }
      _sawRoot = true;
    } else if (_stack.length == 1) {
      if (local == 'EncryptedData') {
        _inData = true;
        _dataDepth = _stack.length + 1;
        _algorithms.clear();
        _uris.clear();
      } else {
        // EncryptedKey and anything else at the top is key material or an
        // unknown scheme.
        _drm ??= 'unexpected $local element';
      }
    } else if (_inData) {
      if (local == 'EncryptedData' || !_benignChildren.contains(local)) {
        _drm ??= 'unexpected $local inside EncryptedData';
      } else if (local == 'EncryptionMethod') {
        _algorithms.add(attrs['Algorithm'] ?? '');
      } else if (local == 'CipherReference') {
        _uris.add(attrs['URI'] ?? '');
      }
    } else {
      _drm ??= 'unexpected $local element';
    }
    _stack.add(qname);
  }

  void _close(String qname) {
    if (_stack.isEmpty || _stack.last != qname) {
      throw const FormatException('mismatched end tag');
    }
    _stack.removeLast();
    if (_inData && _stack.length + 1 == _dataDepth) {
      _finishData();
      _inData = false;
    }
    if (_stack.isEmpty) _rootClosed = true;
  }

  void _finishData() {
    if (_algorithms.length != 1 ||
        (_algorithms.single != idpfFontObfuscation &&
            _algorithms.single != adobeFontObfuscation)) {
      _drm ??=
          'algorithm ${_algorithms.isEmpty ? '(none)' : _algorithms.join(',')}';
      return;
    }
    if (_uris.length != 1 || !_isFontUri(_uris.single)) {
      _drm ??=
          'obfuscation of ${_uris.isEmpty ? '(nothing)' : _uris.join(',')}';
    }
  }

  static bool _isFontUri(String uri) {
    final path = uri.split('#').first.split('?').first;
    final slash = path.lastIndexOf('/');
    final base = path.substring(slash + 1);
    final dot = base.lastIndexOf('.');
    if (dot < 0) return false;
    return obfuscatableFontExtensions.contains(
      base.substring(dot + 1).toLowerCase(),
    );
  }
}

import 'dart:typed_data';

import '../import/folder_plan.dart';
import 'document_access.dart';
import 'grant_budget.dart';

/// In-memory [DocumentAccess] for tests (pure Dart). Grants honour a
/// configurable [grantLimit] and evict the oldest first, like Android.
class FakeDocumentAccess implements DocumentAccess, GrantLimitSource {
  FakeDocumentAccess({this.grantLimit = 512});

  /// Most grants held at once; taking one more drops the oldest.
  int grantLimit;

  final Map<String, _Doc> _docs = {};
  final List<DocumentGrant> _grants = [];
  final Map<int, OpenedDocument> _open = {};
  int _clock = 1;
  int _nextHandle = 1;

  /// Handles opened and not yet closed.
  Set<int> get openHandles => _open.keys.toSet();

  @override
  Future<int> platformGrantLimit() async => grantLimit;

  /// Adds a document. [parentTree] is the tree grant that covers it (for
  /// tree children); a standalone document is covered by a grant on [uri].
  void addDocument(
    String uri, {
    required String displayName,
    int sizeBytes = 0,
    int lastModifiedMs = 0,
    String mimeType = 'audio/mpeg',
    String? parentTree,
    String? relativePath,
    bool seekable = true,
    bool downloaded = true,
    int flags = 0,
    Uint8List? bytes,
  }) {
    _docs[uri] = _Doc(
      displayName: displayName,
      sizeBytes: sizeBytes,
      lastModifiedMs: lastModifiedMs,
      mimeType: mimeType,
      parentTree: parentTree,
      relativePath: relativePath ?? displayName,
      seekable: seekable,
      downloaded: downloaded,
      flags: flags,
      bytes: bytes,
      isTree: mimeType == 'vnd.android.document/directory',
    );
  }

  /// Streams opened with [openStream] and not yet closed.
  int get openStreams => _openStreams;
  int _openStreams = 0;

  /// The bytes given to [addDocument] for [uri], if any.
  Uint8List? documentBytes(String uri) => _docs[uri]?.bytes;

  /// Uris opened with [openStream], in call order.
  final List<String> streamed = [];

  /// When set, a stream fails with `other` once it has served this many
  /// bytes (a provider that drops the connection).
  int? streamFailsAfter;

  /// Called before each stream read, with the uri and the bytes served so
  /// far (for tests that cancel in the middle of a copy).
  void Function(String uri, int served)? onStreamRead;

  /// Registers a tree (a folder document). Children are added with
  /// [addDocument] and `parentTree: treeUri`.
  void addTree(String treeUri) {
    _docs[treeUri] = _Doc(
      displayName: treeUri,
      sizeBytes: 0,
      lastModifiedMs: 0,
      mimeType: 'vnd.android.document/directory',
      parentTree: null,
      relativePath: '',
      seekable: false,
      flags: 0,
      isTree: true,
    );
  }

  /// Simulates the document disappearing (deleted or moved).
  void removeDocument(String uri) => _docs.remove(uri);

  /// Whether the document at [uri] exists, whatever the grants say.
  bool hasDocument(String uri) => _docs.containsKey(uri);

  /// Simulates the system dropping the grant on [uri] without telling us.
  void revoke(String uri) => _grants.removeWhere((g) => g.uri == uri);

  /// Seeds a grant without existence checks (as a picker would have).
  void seedGrant(String uri) => _grant(uri);

  final Set<String> _temporary = {};

  /// A sender's temporary read permission (a share or open-in): [uri] can be
  /// read but is never in [persistedGrants], so no sweep or release touches
  /// it.
  void grantTemporarily(String uri) => _temporary.add(uri);

  bool _covered(String uri) {
    final doc = _docs[uri];
    return _temporary.contains(uri) ||
        _grants.any((g) => g.uri == uri || g.uri == doc?.parentTree);
  }

  void _grant(String uri) {
    _grants.removeWhere((g) => g.uri == uri);
    _grants.add(DocumentGrant(uri, persistedAtMs: _clock++));
    while (_grants.length > grantLimit) {
      _grants.removeAt(0);
    }
  }

  @override
  Future<List<DocumentGrant>> persistedGrants() async =>
      List.unmodifiable(_grants);

  @override
  Future<void> takeGrant(String uri) async {
    if (!_docs.containsKey(uri)) {
      throw DocumentException(DocumentErrorKind.notFound, uri);
    }
    _grant(uri);
  }

  @override
  Future<void> releaseGrant(String uri) async => revoke(uri);

  @override
  Future<List<DocumentStat>> stat(List<String> uris) async => [
    for (final uri in uris) _stat(uri),
  ];

  DocumentStat _stat(String uri) {
    final doc = _docs[uri];
    if (!_covered(uri)) {
      return DocumentStat.failed(uri, DocumentErrorKind.revoked);
    }
    if (doc == null) {
      return DocumentStat.failed(uri, DocumentErrorKind.notFound);
    }
    return DocumentStat.ok(
      uri: uri,
      displayName: doc.displayName,
      sizeBytes: doc.sizeBytes,
      lastModifiedMs: doc.lastModifiedMs,
      flags: doc.flags,
      mimeType: doc.mimeType,
      downloaded: doc.downloaded,
    );
  }

  @override
  Future<List<DocumentEntry>> listTree(
    String treeUri, {
    FolderImportLimits limits = const FolderImportLimits(),
  }) async {
    if (!_covered(treeUri)) {
      throw DocumentException(DocumentErrorKind.revoked, treeUri);
    }
    if (!_docs.containsKey(treeUri)) {
      throw DocumentException(DocumentErrorKind.notFound, treeUri);
    }
    final entries = <DocumentEntry>[
      for (final MapEntry(:key, :value) in _docs.entries)
        if (value.parentTree == treeUri)
          DocumentEntry(
            uri: key,
            displayName: value.displayName,
            relativePath: value.relativePath,
            isDirectory: value.isTree,
            sizeBytes: value.sizeBytes,
            lastModifiedMs: value.lastModifiedMs,
            mimeType: value.mimeType,
          ),
    ];
    if (limits.ignoreDeeper) {
      entries.removeWhere(
        (e) => '/'.allMatches(e.relativePath).length > limits.maxDepth,
      );
    }
    if (entries.length > limits.maxEntries) {
      throw const DocumentException(
        DocumentErrorKind.limitExceeded,
        'The folder has too many entries.',
      );
    }
    for (final e in entries) {
      if ('/'.allMatches(e.relativePath).length + 1 > limits.maxDepth + 1) {
        throw const DocumentException(
          DocumentErrorKind.limitExceeded,
          'The folder is nested too deeply.',
        );
      }
    }
    return entries;
  }

  @override
  Future<OpenedDocument> open(String uri) async {
    final doc = _docs[uri];
    if (!_covered(uri)) {
      throw DocumentException(DocumentErrorKind.revoked, uri);
    }
    if (doc == null) throw DocumentException(DocumentErrorKind.notFound, uri);
    if (!doc.downloaded) {
      throw DocumentException(DocumentErrorKind.notDownloaded, uri);
    }
    if (!doc.seekable) {
      throw DocumentException(DocumentErrorKind.notSeekable, uri);
    }
    final handle = _nextHandle++;
    final opened = OpenedDocument(
      handle: handle,
      fd: 100 + handle,
      sizeBytes: doc.sizeBytes,
    );
    _open[handle] = opened;
    return opened;
  }

  @override
  Future<DocumentByteStream> openStream(String uri) async {
    final doc = _docs[uri];
    if (!_covered(uri)) {
      throw DocumentException(DocumentErrorKind.revoked, uri);
    }
    if (doc == null) throw DocumentException(DocumentErrorKind.notFound, uri);
    streamed.add(uri);
    _openStreams++;
    return _FakeStream(this, uri, doc.bytes, doc.sizeBytes);
  }

  @override
  Future<void> close(int handle) async => _open.remove(handle);
}

final class _FakeStream implements DocumentByteStream {
  _FakeStream(this._owner, this._uri, this._bytes, this._size);

  final FakeDocumentAccess _owner;
  final String _uri;
  final Uint8List? _bytes;
  final int _size;
  int _position = 0;
  bool _closed = false;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    if (_closed) throw StateError('read after close');
    _owner.onStreamRead?.call(_uri, _position);
    final limit = _owner.streamFailsAfter;
    if (limit != null && _position >= limit) {
      throw const DocumentException(DocumentErrorKind.other, 'connection lost');
    }
    final total = _bytes?.length ?? _size;
    var n = length < buffer.length ? length : buffer.length;
    if (n > total - _position) n = total - _position;
    if (limit != null && n > limit - _position) n = limit - _position;
    if (n <= 0) return 0;
    final data = _bytes;
    if (data != null) {
      buffer.setRange(0, n, data, _position);
    } else {
      buffer.fillRange(0, n, 0);
    }
    _position += n;
    return n;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _owner._openStreams--;
  }
}

final class _Doc {
  _Doc({
    required this.displayName,
    required this.sizeBytes,
    required this.lastModifiedMs,
    required this.mimeType,
    required this.parentTree,
    required this.relativePath,
    required this.seekable,
    this.downloaded = true,
    required this.flags,
    this.bytes,
    this.isTree = false,
  });

  final String displayName;
  final int sizeBytes;
  final int lastModifiedMs;
  final String mimeType;
  final String? parentTree;
  final String relativePath;
  final bool seekable;
  final bool downloaded;
  final int flags;
  final Uint8List? bytes;
  final bool isTree;
}

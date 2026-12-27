import 'package:flutter/services.dart';
import 'package:golpo_core/golpo_core.dart';

/// The method channel `DocumentsChannel.kt` (Android) and
/// `DocumentsChannel.swift` (iOS, over security-scoped bookmarks, design
/// L11) answer on, with the same calls.
const documentsChannelName = 'me.nafiulis.golpo/documents';

/// golpo_core's [DocumentAccess] over the `documents` method channel
/// (add-library design L1). Read-only: the channel has no write or delete
/// call.
final class MethodChannelDocumentAccess
    implements DocumentAccess, GrantLimitSource {
  /// Creates the adapter; [channel] is a seam for tests.
  MethodChannelDocumentAccess({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(documentsChannelName);

  final MethodChannel _channel;

  @override
  Future<List<DocumentGrant>> persistedGrants() async {
    final answer = await _invoke<List<Object?>>('persistedGrants');
    return [
      for (final item in answer ?? const <Object?>[])
        _grantOf(item! as Map<Object?, Object?>),
    ];
  }

  /// 128 on Android 8 to 10, 512 from Android 11 (design L2), a number
  /// nobody reaches on iOS, which sets no limit; the safe 128
  /// when the platform does not answer.
  @override
  Future<int> platformGrantLimit() async {
    try {
      return await _invoke<int>('platformGrantLimit') ?? 128;
    } on Object {
      return 128;
    }
  }

  DocumentGrant _grantOf(Map<Object?, Object?> m) => DocumentGrant(
    m['uri']! as String,
    persistedAtMs: (m['persistedAtMs'] as num?)?.toInt(),
  );

  @override
  Future<void> takeGrant(String uri) =>
      _invoke<Object?>('takeGrant', {'uri': uri});

  @override
  Future<void> releaseGrant(String uri) =>
      _invoke<Object?>('releaseGrant', {'uri': uri});

  @override
  Future<List<DocumentStat>> stat(List<String> uris) async {
    final answer = await _invoke<List<Object?>>('stat', {'uris': uris});
    return [
      for (final item in answer ?? const <Object?>[]) _statOf(item! as Map),
    ];
  }

  DocumentStat _statOf(Map<Object?, Object?> m) {
    final uri = m['uri']! as String;
    final error = m['error'] as String?;
    if (error != null) {
      return DocumentStat.failed(
        uri,
        _kind(error),
        (m['message'] as String?) ?? '',
      );
    }
    return DocumentStat.ok(
      uri: uri,
      displayName: (m['displayName'] as String?) ?? '',
      sizeBytes: (m['size'] as num?)?.toInt() ?? 0,
      lastModifiedMs: (m['lastModified'] as num?)?.toInt(),
      flags: (m['flags'] as num?)?.toInt() ?? 0,
      mimeType: m['mimeType'] as String?,
      downloaded: (m['downloaded'] as bool?) ?? true,
    );
  }

  @override
  Future<List<DocumentEntry>> listTree(
    String treeUri, {
    FolderImportLimits limits = const FolderImportLimits(),
  }) async {
    final answer = await _invoke<List<Object?>>('listTree', {
      'treeUri': treeUri,
      'maxDepth': limits.maxDepth,
      'maxEntries': limits.maxEntries,
      'ignoreDeeper': limits.ignoreDeeper,
    });
    return [
      for (final item in answer ?? const <Object?>[])
        _entryOf(item! as Map<Object?, Object?>),
    ];
  }

  DocumentEntry _entryOf(Map<Object?, Object?> m) => DocumentEntry(
    uri: m['uri']! as String,
    displayName: (m['displayName'] as String?) ?? '',
    relativePath: (m['relativePath'] as String?) ?? '',
    isDirectory: (m['isDirectory'] as bool?) ?? false,
    sizeBytes: (m['size'] as num?)?.toInt(),
    lastModifiedMs: (m['lastModified'] as num?)?.toInt(),
    mimeType: m['mimeType'] as String?,
  );

  @override
  Future<OpenedDocument> open(String uri) async {
    final m = await _invoke<Map<Object?, Object?>>('open', {'uri': uri});
    if (m == null) {
      throw const DocumentException(DocumentErrorKind.other, 'No answer.');
    }
    return OpenedDocument(
      handle: (m['handle']! as num).toInt(),
      fd: (m['fd']! as num).toInt(),
      sizeBytes: (m['size']! as num).toInt(),
    );
  }

  @override
  Future<DocumentByteStream> openStream(String uri) async {
    final m = await _invoke<Map<Object?, Object?>>('openStream', {'uri': uri});
    if (m == null) {
      throw const DocumentException(DocumentErrorKind.other, 'No answer.');
    }
    return _ChannelStream(this, (m['handle']! as num).toInt());
  }

  @override
  Future<void> close(int handle) =>
      _invoke<Object?>('close', {'handle': handle});

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw DocumentException(_kind(e.code), e.message ?? '');
    }
  }

  static DocumentErrorKind _kind(String code) => switch (code) {
    'revoked' => DocumentErrorKind.revoked,
    'notFound' => DocumentErrorKind.notFound,
    'notSeekable' => DocumentErrorKind.notSeekable,
    'notDownloaded' => DocumentErrorKind.notDownloaded,
    'limitExceeded' => DocumentErrorKind.limitExceeded,
    _ => DocumentErrorKind.other,
  };
}

/// A sequential read of one document, chunk by chunk over the channel.
final class _ChannelStream implements DocumentByteStream {
  _ChannelStream(this._access, this._handle);

  final MethodChannelDocumentAccess _access;
  final int _handle;
  bool _closed = false;

  @override
  Future<int> readInto(Uint8List buffer, int length) async {
    final want = length < buffer.length ? length : buffer.length;
    final bytes = await _access._invoke<Uint8List>('read', {
      'handle': _handle,
      'length': want,
    });
    if (bytes == null || bytes.isEmpty) return 0;
    buffer.setRange(0, bytes.length, bytes);
    return bytes.length;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _access.close(_handle);
  }
}

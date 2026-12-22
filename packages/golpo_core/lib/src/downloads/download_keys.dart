/// Content keys of encrypted downloads (add-search-and-downloads task 3.9;
/// design D9; downloads spec "Host-side decryption").
///
/// Keys never reach the download database, a log, an error text or a
/// `toString`: the manager stores only the scheme name. A [DownloadKeyVault]
/// is the one place they are read from. The host's vault keeps them in the
/// platform secure store (`golpo_plugin_host`'s `ContentKeyStore`, under
/// `golpo.book.<bookId>.key`); tests use a fake.
library;

import 'dart:typed_data';

import '../plugins/contracts/download_descriptor.dart';
import 'download_models.dart';

/// The key and IV for decrypting one file. Sendable to an isolate (it is
/// copied there). The byte lists are this object's own copies: [wipe]
/// zeroes them once the work is done. `toString` never shows them.
final class FileKeyMaterial {
  /// Copies [key] and [iv]. Throws [ArgumentError] (naming only lengths)
  /// when they do not fit [scheme].
  factory FileKeyMaterial({
    required ContentKeyScheme scheme,
    required List<int> key,
    required List<int> iv,
  }) {
    if (key.length != scheme.keyLength) {
      throw ArgumentError(
        'a ${scheme.wireName} key must be ${scheme.keyLength} bytes',
        'key',
      );
    }
    if (iv.length != scheme.ivLength) {
      throw ArgumentError(
        'a ${scheme.wireName} IV must be ${scheme.ivLength} bytes',
        'iv',
      );
    }
    return FileKeyMaterial._(
      scheme,
      Uint8List.fromList(key),
      Uint8List.fromList(iv),
    );
  }

  /// The material for file [ordinal] under [contentKey]: its book IV, or
  /// [fileIv] (the descriptor file's own) for a per-file key. Null when a
  /// per-file key has no IV for the file.
  static FileKeyMaterial? fromContentKey(
    ContentKey contentKey, {
    List<int>? fileIv,
  }) {
    final iv = contentKey.perFile ? fileIv : contentKey.iv;
    if (iv == null || iv.length != contentKey.scheme.ivLength) return null;
    return FileKeyMaterial(
      scheme: contentKey.scheme,
      key: contentKey.key,
      iv: iv,
    );
  }

  FileKeyMaterial._(this.scheme, this.key, this.iv);

  final ContentKeyScheme scheme;

  /// [ContentKeyScheme.keyLength] bytes. Secret.
  final Uint8List key;

  /// [ContentKeyScheme.ivLength] bytes: the CTR initial counter block or the
  /// GCM nonce. Treated as secret too.
  final Uint8List iv;

  /// Overwrites [key] and [iv] with zeros. Dart cannot promise that no other
  /// copy is left in the heap (an isolate message, a cipher's key schedule
  /// until it is collected), but this one is gone.
  void wipe() {
    key.fillRange(0, key.length, 0);
    iv.fillRange(0, iv.length, 0);
  }

  @override
  String toString() =>
      'FileKeyMaterial(${scheme.wireName}, key: [redacted], iv: [redacted])';
}

/// Where the decryptor reads content keys, and what forgets them (design
/// D9: "deleted at completion or cancel"; spec "Key removed after use").
///
/// Implementations never put key bytes in an exception message. A vault
/// that keeps one key for a whole book (the host's) may keep it through
/// [deleteFile] and delete it in [deleteEntry]; one that keeps a key per
/// file deletes it in [deleteFile].
abstract interface class DownloadKeyVault {
  /// The key material for file [ordinal] of [entry], or null when there is
  /// none (never stored, already deleted, unreadable).
  Future<FileKeyMaterial?> read(DownloadEntry entry, int ordinal);

  /// File [ordinal] of [entry] is decrypted and staged: it needs its key no
  /// more.
  Future<void> deleteFile(DownloadEntry entry, int ordinal);

  /// [entry] was handed off, cancelled or removed: deletes every key it
  /// has. Deleting nothing succeeds.
  Future<void> deleteEntry(DownloadEntry entry);
}

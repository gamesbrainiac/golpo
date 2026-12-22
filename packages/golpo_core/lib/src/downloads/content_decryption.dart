/// The host's content ciphers (add-search-and-downloads task 3.9; design
/// D9; plugin-host-api spec "Content-key descriptors"), chunk by chunk so
/// memory does not depend on the file's length.
///
/// No cipher is written here: both come from vetted packages.
/// * `aes-128-ctr`, `aes-256-ctr`: `package:cryptography`'s pure-Dart
///   `DartAesCtr` (`newState`, `initialize`, `convertChunkSync`). The IV is
///   the full 16-byte initial counter block, incremented big-endian over all
///   128 bits (`ContentKeyScheme.ivLength`, the SDK's `ContentKeyScheme`
///   type in `contracts.d.ts`), exactly NIST SP 800-38A's CTR.
/// * `aes-256-gcm`: `package:pointycastle`'s `GCMBlockCipher` over
///   `AESEngine` (owner decision of 2026-12-22, `openspec/config.yaml`):
///   `processBytes` per chunk, the tag checked in `doFinal`. The 12-byte IV
///   is the nonce; the 16-byte tag is the last 16 bytes of the file
///   (`ContentKeyScheme.tagLength`: "appended to each file's ciphertext").
///   The contract names no associated data, so there is none.
///
/// Pure Dart (no `dart:io`); the file side is `IsolateFileDecryptor`.
library;

import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as c;
import 'package:cryptography/dart.dart' as c;
import 'package:pointycastle/api.dart' as pc;
import 'package:pointycastle/block/aes.dart' as pc;
import 'package:pointycastle/block/modes/gcm.dart' as pc;

import '../plugins/contracts/download_descriptor.dart';
import 'download_keys.dart';

/// The ciphertext is not authentic (GCM tag mismatch, or too short to hold
/// a tag): wrong key, wrong IV, a flipped bit or a truncated file. Its text
/// never names key, IV or data.
final class ContentAuthenticationFailed implements Exception {
  const ContentAuthenticationFailed();

  @override
  String toString() => 'ContentAuthenticationFailed: the file did not verify';
}

/// Decrypts one file's bytes in order. [update] returns the plain bytes it
/// can release so far; [finish] returns the rest and, for an authenticated
/// scheme, throws [ContentAuthenticationFailed] unless the tag verifies.
/// For GCM no byte released before [finish] returns may be trusted: write
/// it only to a temporary file.
abstract interface class ChunkDecryptor {
  /// Starts a decryptor for [material]. Its key and IV are copied, so
  /// [material] may be wiped at once.
  static Future<ChunkDecryptor> open(FileKeyMaterial material) async =>
      switch (material.scheme) {
        ContentKeyScheme.aes128Ctr ||
        ContentKeyScheme.aes256Ctr => await _CtrDecryptor.open(material),
        ContentKeyScheme.aes256Gcm => _GcmDecryptor(material),
      };

  Uint8List update(Uint8List chunk);

  Uint8List finish();

  /// Drops the key: zeroes this decryptor's own key copy (and, where the
  /// package allows, its key object). Safe to call more than once.
  void wipe();
}

final class _CtrDecryptor implements ChunkDecryptor {
  _CtrDecryptor(this._state, this._secret);

  static Future<_CtrDecryptor> open(FileKeyMaterial material) async {
    final cipher = c.DartAesCtr(
      macAlgorithm: c.MacAlgorithm.empty,
      secretKeyLength: material.scheme.keyLength,
    );
    final secret = c.SecretKeyData(Uint8List.fromList(material.key));
    final state = cipher.newState();
    await state.initialize(
      isEncrypting: false,
      secretKey: secret,
      nonce: Uint8List.fromList(material.iv),
    );
    return _CtrDecryptor(state, secret);
  }

  final c.CipherState _state;
  final c.SecretKeyData _secret;

  @override
  Uint8List update(Uint8List chunk) {
    final out = _state.convertChunkSync(chunk);
    return out is Uint8List ? out : Uint8List.fromList(out);
  }

  @override
  Uint8List finish() => Uint8List(0);

  @override
  void wipe() {
    if (!_secret.isDestroyed) _secret.destroy();
  }
}

final class _GcmDecryptor implements ChunkDecryptor {
  _GcmDecryptor(FileKeyMaterial material)
    : _key = Uint8List.fromList(material.key) {
    _gcm.init(
      false,
      pc.AEADParameters(
        pc.KeyParameter(_key),
        material.scheme.tagLength * 8,
        Uint8List.fromList(material.iv),
        Uint8List(0),
      ),
    );
  }

  /// The copy the cipher holds (pointycastle keeps this very list).
  final Uint8List _key;
  final pc.GCMBlockCipher _gcm = pc.GCMBlockCipher(pc.AESEngine());

  /// Bytes not yet given to the cipher: fewer than one block. pointycastle
  /// 4.0.0's `GCMBlockCipher.processBytes` is only correct when every call
  /// leaves it on a block boundary: with a partial block left from one
  /// call, the next one reads from the wrong input offset (the tag then
  /// fails), and a first call shorter than the tag throws a `RangeError`.
  /// So it is fed whole blocks only, and the rest in [finish].
  Uint8List _pending = Uint8List(0);

  /// Bytes given to the cipher so far.
  int _fed = 0;

  @override
  Uint8List update(Uint8List chunk) {
    final block = _gcm.blockSize;
    final data = Uint8List(_pending.length + chunk.length)
      ..setAll(0, _pending)
      ..setAll(_pending.length, chunk);
    final whole = data.length - data.length % block;
    _pending = Uint8List.sublistView(data, whole);
    if (whole == 0) return Uint8List(0);
    return _feed(data, whole);
  }

  Uint8List _feed(Uint8List data, int length) {
    // Out holds at most the held-back tag, a partial block and the input.
    final out = Uint8List(length + 2 * _gcm.blockSize);
    final n = _gcm.processBytes(data, 0, length, out, 0);
    _fed += length;
    return Uint8List.sublistView(out, 0, n);
  }

  @override
  Uint8List finish() {
    // Fewer bytes than a tag: nothing can verify.
    if (_fed + _pending.length < _gcm.macSize) {
      throw const ContentAuthenticationFailed();
    }
    final last = _pending.isEmpty
        ? Uint8List(0)
        : _feed(_pending, _pending.length);
    _pending = Uint8List(0);
    final out = Uint8List(2 * _gcm.blockSize);
    final int n;
    try {
      n = _gcm.doFinal(out, 0);
    } on pc.InvalidCipherTextException {
      throw const ContentAuthenticationFailed();
    }
    return Uint8List(last.length + n)
      ..setAll(0, last)
      ..setRange(last.length, last.length + n, out);
  }

  @override
  void wipe() {
    _key.fillRange(0, _key.length, 0);
    _pending = Uint8List(0);
  }
}

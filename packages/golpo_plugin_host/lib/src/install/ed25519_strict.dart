/// Strict Ed25519 verification (RFC 8032 section 5.1.7 plus the checks the
/// underlying library leaves out).
///
/// `package:cryptography`'s `DartEd25519.verify` rejects `S >= L` and
/// non-canonical point encodings, but it accepts small-order public keys:
/// with the identity point as public key, `R` = identity and `S` = 0 verifies
/// for every message. A hostile publisher could use such a key to make one
/// signature valid for any manifest. This file therefore checks, before the
/// library is asked:
///
/// * the public key `A` and the commitment `R` are canonical encodings
///   (`y < p`, and no sign bit on a point with `x = 0`) of points on the curve;
/// * neither `A` nor `R` has small order (`[8]P` is not the identity);
/// * `S < L` (the scalar is canonical, so a signature cannot be mutated into
///   a second valid one by adding `L`).
///
/// The arithmetic below is plain `BigInt` on affine coordinates. It handles
/// only public data (keys and signatures), so it need not be constant time.
library;

import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Length of an Ed25519 public key in bytes.
const ed25519PublicKeyLength = 32;

/// Length of an Ed25519 signature in bytes.
const ed25519SignatureLength = 64;

// not-a-limit: Ed25519 field prime 2^255 - 19 (RFC 8032)
final BigInt _p = (BigInt.one << 255) - BigInt.from(19);

/// Group order L = 2^252 + 27742317777372353535851937790883648493.
final BigInt _l =
    (BigInt.one << 252) + // not-a-limit: Ed25519 group order (RFC 8032)
    BigInt.parse('27742317777372353535851937790883648493');

final BigInt _d =
    // not-a-limit: Ed25519 curve constant d = -121665/121666 (RFC 8032)
    (BigInt.from(-121665) * BigInt.from(121666).modInverse(_p)) % _p;

final BigInt _sqrtMinusOne = BigInt.two.modPow(
  (_p - BigInt.one) ~/ BigInt.from(4),
  _p,
);

/// A point in affine coordinates.
typedef _Point = (BigInt x, BigInt y);

BigInt _littleEndian(List<int> bytes) {
  var v = BigInt.zero;
  for (var i = bytes.length - 1; i >= 0; i--) {
    v = (v << 8) | BigInt.from(bytes[i]);
  }
  return v;
}

/// Decodes a 32-byte point encoding per RFC 8032 section 5.1.3, or null when
/// it is not a canonical encoding of a curve point.
_Point? _decode(List<int> encoded) {
  if (encoded.length != ed25519PublicKeyLength) return null;
  final bytes = Uint8List.fromList(encoded);
  final sign = bytes[31] >> 7;
  bytes[31] &= 0x7F;
  final y = _littleEndian(bytes);
  if (y >= _p) return null;
  final y2 = (y * y) % _p;
  final u = (y2 - BigInt.one) % _p;
  final v = (_d * y2 + BigInt.one) % _p;
  final x2 = (u * v.modInverse(_p)) % _p;
  if (x2 == BigInt.zero) {
    if (sign == 1) return null;
    return (BigInt.zero, y);
  }
  var x = x2.modPow((_p + BigInt.from(3)) ~/ BigInt.from(8), _p);
  if ((x * x - x2) % _p != BigInt.zero) {
    x = (x * _sqrtMinusOne) % _p;
    if ((x * x - x2) % _p != BigInt.zero) return null;
  }
  if ((x.isOdd ? 1 : 0) != sign) x = _p - x;
  return (x, y);
}

/// Complete twisted Edwards addition (a = -1).
_Point _add(_Point a, _Point b) {
  final (x1, y1) = a;
  final (x2, y2) = b;
  final t = (_d * x1 % _p * x2 % _p * y1 % _p * y2) % _p;
  final x3 = ((x1 * y2 + y1 * x2) % _p) * (BigInt.one + t).modInverse(_p) % _p;
  final y3 =
      ((y1 * y2 + x1 * x2) % _p) * ((BigInt.one - t) % _p).modInverse(_p) % _p;
  return (x3, y3);
}

bool _hasSmallOrder(_Point point) {
  var q = point;
  for (var i = 0; i < 3; i++) {
    q = _add(q, q);
  }
  return q.$1 == BigInt.zero && q.$2 == BigInt.one;
}

/// Whether [encoded] is a canonical encoding of a curve point that does not
/// have small order: the only public keys [verifyEd25519Strict] accepts.
bool isAcceptableEd25519PublicKey(List<int> encoded) {
  final point = _decode(encoded);
  return point != null && !_hasSmallOrder(point);
}

/// Verifies an Ed25519 [signature] by [publicKey] over [message] with every
/// strictness check described in this library. Never throws on malformed
/// input; returns false instead.
Future<bool> verifyEd25519Strict({
  required List<int> message,
  required List<int> signature,
  required List<int> publicKey,
}) async {
  if (publicKey.length != ed25519PublicKeyLength ||
      signature.length != ed25519SignatureLength) {
    return false;
  }
  if (!isAcceptableEd25519PublicKey(publicKey)) return false;
  final r = _decode(signature.sublist(0, ed25519PublicKeyLength));
  if (r == null || _hasSmallOrder(r)) return false;
  if (_littleEndian(signature.sublist(ed25519PublicKeyLength)) >= _l) {
    return false;
  }
  try {
    return await DartEd25519().verify(
      Uint8List.fromList(message),
      signature: Signature(
        Uint8List.fromList(signature),
        publicKey: SimplePublicKey(
          Uint8List.fromList(publicKey),
          type: KeyPairType.ed25519,
        ),
      ),
    );
  } on Object {
    // A library error on input that passed the checks above is treated as a
    // failed verification, never as success.
    return false;
  }
}

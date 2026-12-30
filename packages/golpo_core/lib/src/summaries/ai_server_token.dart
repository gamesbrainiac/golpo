/// The token of an AI server, tied to the one address it was entered for
/// (add-book-summaries design D3).
library;

import 'dart:convert';

import 'ai_server_address.dart';
import 'ai_server_failure.dart';

/// A token and the scheme, host and port it belongs to.
final class AiServerToken {
  const AiServerToken._(this._origin, this._value);

  /// Checks [typed]: visible ASCII only, so no line break can add a header.
  /// Fails with [AiServerFailure.invalidToken]; nothing is cut off silently.
  factory AiServerToken.parse(String typed, AiServerAddress address) {
    if (typed.length > _maxLength || !_visible.hasMatch(typed)) {
      throw const AiServerException(AiServerFailure.invalidToken);
    }
    return AiServerToken._(address.origin, typed);
  }

  /// Reads what [toStored] wrote; null when it is damaged.
  static AiServerToken? fromStored(String stored) {
    try {
      if (jsonDecode(stored)
          case {'origin': final String origin, 'token': final String value}
          when _visible.hasMatch(value)) {
        return AiServerToken._(origin, value);
      }
    } on FormatException {
      // Damaged: treated as no token. The error quotes the text, so it stops
      // here.
    }
    return null;
  }

  final String _origin;
  final String _value;

  /// The value for the secure storage and for nothing else.
  String toStored() => jsonEncode({'origin': _origin, 'token': _value});

  /// The `Authorization` header for [address], or null when the token was
  /// entered for another scheme, host or port.
  String? headerFor(AiServerAddress address) =>
      address.origin == _origin ? 'Bearer $_value' : null;

  @override
  String toString() => 'AiServerToken(hidden)';
}

const _maxLength = 8192;
final _visible = RegExp(r'^[\x21-\x7e]+(?![\s\S])');

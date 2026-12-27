/// The assets of an app that holds the TEST ONLY first-party key, whatever
/// key the real app ships (add-reference-plugins task 2.12): the key file, the
/// revocation list and the bundled plugins, all for that one key. Everything
/// else comes from the real bundle.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'plugin_package.dart';

/// The bundle. Its index marks as placeholder the plugins [placeholder] picks,
/// by default all of them, as a bundle signed with the TEST ONLY key does.
final class TestOnlyAppBundle extends CachingAssetBundle {
  TestOnlyAppBundle({bool Function(String id)? placeholder})
    : _placeholder = placeholder ?? ((_) => true);

  final bool Function(String id) _placeholder;

  /// The bundled packages signed again, kept for the whole test file.
  static final _packages = <String, Future<Uint8List>>{};

  static Future<TestSigningKey> _key() =>
      TestSigningKey.fromLabel('golpo TEST ONLY first-party key');

  @override
  Future<ByteData> load(String key) async => switch (key) {
    firstPartyKeysAssetKey => _json({
      'format': firstPartyKeysFormat,
      'version': firstPartyKeysVersion,
      'keys': [(await _key()).keyId],
    }),
    revocationListAssetKey => ByteData.sublistView(
      await signRevocationList(RevocationList.body(sequence: 1), await _key()),
    ),
    bundledIndexAssetKey => _json(await _index()),
    _ when key.endsWith('.golpo') => ByteData.sublistView(
      await (_packages[key] ??= _signedAgain(key)),
    ),
    _ => await rootBundle.load(key),
  };

  static Future<Uint8List> _signedAgain(String key) async {
    final data = await rootBundle.load(key);
    return signPackageAgain(
      Stream.value(Uint8List.sublistView(data)),
      await _key(),
    );
  }

  Future<Object?> _index() async {
    final json = jsonDecode(
      await rootBundle.loadString(bundledIndexAssetKey),
    ) as Map<String, Object?>;
    return {
      ...json,
      'plugins': [
        for (final entry
            in (json['plugins']! as List<Object?>).cast<Map<String, Object?>>())
          {...entry, 'placeholder': _placeholder(entry['id']! as String)},
      ],
    };
  }

  static ByteData _json(Object? json) =>
      ByteData.sublistView(utf8.encode(jsonEncode(json)));
}

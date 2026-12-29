import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

void main() {
  const host = HostApiSupport(major: 1, minor: 4);

  // (declared version, label, compatible, expected code when incompatible)
  final cases = <(String, String, bool, String?)>[
    ('1.4', 'equal version is compatible', true, null),
    ('1.0', 'minor 0 is compatible', true, null),
    ('1.1', 'older minor is compatible', true, null),
    ('1.5', 'minor one above is too new', false, 'package.api-too-new'),
    ('1.9', 'minor well above is too new', false, 'package.api-too-new'),
    ('2.0', 'major one above is too new', false, 'package.api-too-new'),
    ('0.3', 'major one below is unsupported', false, 'package.api-unsupported'),
  ];

  group('checkApiCompatibility', () {
    for (final (text, label, compatible, code) in cases) {
      test(label, () {
        final declared = ApiVersion.tryParse(text)!;
        final result = checkApiCompatibility(declared, host: host);
        if (compatible) {
          expect(result, isA<ApiCompatible>());
          expect((result as ApiCompatible).version, declared);
        } else {
          expect(result, isA<ApiIncompatible>());
          final error = (result as ApiIncompatible).error;
          expect(error.codeName, code);
          expect(error.message, isNotEmpty);
        }
      });
    }

    test('a retired host major makes the plugin unsupported', () {
      final result = checkApiCompatibility(
        const ApiVersion(1, 2),
        host: const HostApiSupport(major: 2, minor: 0),
      );
      expect(result, isA<ApiIncompatible>());
      expect(
        (result as ApiIncompatible).error.code,
        PackageErrorCode.packageApiUnsupported,
      );
    });

    test('defaults to the single host constant', () {
      expect(hostSupportedApi.major, 1);
      expect(
        checkApiCompatibility(const ApiVersion(1, 0)),
        isA<ApiCompatible>(),
      );
      expect(hostSupportedApi.minor, 4);
      expect(
        checkApiCompatibility(const ApiVersion(1, 1)),
        isA<ApiCompatible>(),
      );
      expect(
        checkApiCompatibility(const ApiVersion(1, 2)),
        isA<ApiCompatible>(),
      );
      expect(
        checkApiCompatibility(const ApiVersion(1, 4)),
        isA<ApiCompatible>(),
      );
      final tooNew = checkApiCompatibility(const ApiVersion(1, 5));
      expect(tooNew, isA<ApiIncompatible>());
      expect(
        (tooNew as ApiIncompatible).error.code,
        PackageErrorCode.packageApiTooNew,
      );
    });
  });
}

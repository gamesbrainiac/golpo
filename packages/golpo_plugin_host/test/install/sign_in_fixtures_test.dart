/// Every manifest of `sign-in/manifests.json` (PLG-117) through the default
/// manifest validators, against its expected result (task PLG-118). The same
/// cases are mirrored in golpo_core `test/plugins/sign_in_domains_test.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';

void main() {
  final file = File('${FixtureSet.read().root.path}/sign-in/manifests.json');
  final items =
      ((jsonDecode(file.readAsStringSync()) as Map<String, Object?>)['items']!
              as List<Object?>)
          .cast<Map<String, Object?>>();

  test('the fixture has the four scenarios and the extra cases', () {
    expect(items, hasLength(greaterThanOrEqualTo(10)));
  });

  for (final item in items) {
    final name = item['name']! as String;
    final expected = item['expected']! as Map<String, Object?>;
    test(name, () {
      final result = validateManifest(
        item['manifest']! as Map<String, Object?>,
      );
      if (expected['valid'] == true) {
        expect(result.errors, isEmpty);
        expect(
          result.manifest!.permissions.signInDomains,
          expected['signInDomains'],
        );
        expect(
          SignInDomains.fromManifest(result.manifest!).hosts,
          expected['signInDomains'],
        );
      } else {
        expect(result.manifest, isNull);
        expect(
          result.errors.where(
            (e) => e.field?.startsWith('permissions.signIn') ?? false,
          ),
          [
            isA<PackageError>()
                .having((e) => e.codeName, 'code', expected['code'])
                .having((e) => e.field, 'field', expected['field'])
                .having((e) => e.value, 'value', expected['value']),
          ],
        );
      }
    });
  }
}

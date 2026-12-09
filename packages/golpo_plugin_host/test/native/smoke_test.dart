// Smoke test for the native build (vendored quickjs-ng + the sandbox shim).
// Needs a C compiler on the host: `dart test` runs hook/build.dart first.
// The security properties of the shim are covered by shim_test.dart.
import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:test/test.dart';

import '../support/shim.dart';

void main() {
  test('the library reports the API version of the header', () {
    expect(golpo_qjs_api_version(), GOLPO_QJS_API_VERSION);
  });

  test('evaluates 1 + 1 to 2', () {
    final sb = Sandbox();
    addTearDown(sb.free);
    final r = sb.eval('1 + 1');
    expect(r.code, GOLPO_QJS_OK);
    expect(r.json, '2');
  });

  test('evaluates a string expression', () {
    final sb = Sandbox();
    addTearDown(sb.free);
    expect(sb.eval('"gol" + "po".toUpperCase()').value, 'golPO');
  });

  test('a syntax error is reported and the sandbox stays usable', () {
    final sb = Sandbox();
    addTearDown(sb.free);
    final r = sb.eval('let = = ;');
    expect(r.code, GOLPO_QJS_E_EXCEPTION);
    expect(r.name, 'SyntaxError');
    expect(sb.eval('40 + 2').json, '42');
  });

  test('creating and freeing 100 sandboxes does not crash', () {
    for (var i = 0; i < 100; i++) {
      final sb = Sandbox();
      expect(sb.eval('$i + 1').json, '${i + 1}');
      expect(sb.free(), GOLPO_QJS_OK);
    }
  });
}

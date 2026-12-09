// Smoke test for the vendored quickjs-ng build (PLG-202). Needs a C compiler on
// the host: `dart test` runs hook/build.dart, which compiles native/quickjs.
import 'dart:ffi';

import 'package:golpo_plugin_host/src/native/quickjs_bindings.dart';
import 'package:test/test.dart';

void main() {
  late Pointer<JSRuntime> rt;
  late Pointer<JSContext> ctx;

  setUp(() {
    rt = jsNewRuntime();
    ctx = jsNewContext(rt);
  });

  tearDown(() {
    jsFreeContext(ctx);
    jsFreeRuntime(rt);
  });

  test('evaluates 1 + 1 to 2', () {
    final r = evalToString(ctx, '1 + 1');
    expect(r.isError, isFalse);
    expect(r.text, '2');
  });

  test('evaluates a string expression', () {
    final r = evalToString(ctx, '"gol" + "po".toUpperCase()');
    expect(r, (text: 'golPO', isError: false));
  });

  test('a syntax error returns an exception value without crashing', () {
    final r = evalToString(ctx, 'let = = ;');
    expect(r.isError, isTrue);
    expect(r.text, contains('SyntaxError'));
    // The context stays usable afterwards.
    expect(evalToString(ctx, '40 + 2').text, '42');
  });

  test('a thrown value is reported as an error', () {
    final r = evalToString(ctx, 'throw new Error("boom")');
    expect(r.isError, isTrue);
    expect(r.text, contains('boom'));
  });

  test('has no ambient modules (std, os, require)', () {
    final r = evalToString(
      ctx,
      "typeof std === 'undefined' && typeof os === 'undefined' "
      "&& typeof require === 'undefined'",
    );
    expect(r, (text: 'true', isError: false));
  });

  test('creating and freeing 100 runtimes does not crash', () {
    for (var i = 0; i < 100; i++) {
      final r = jsNewRuntime();
      final c = jsNewContext(r);
      expect(evalToString(c, '$i + 1').text, '${i + 1}');
      jsFreeContext(c);
      jsFreeRuntime(r);
    }
  });
}

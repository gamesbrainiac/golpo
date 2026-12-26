/// Nothing can bypass the entry guard (task 1.26 of add-plugin-runtime): the
/// shim registers a native function a plugin can call only through
/// `guarded_native`, which checks the CPU budget and the cancel flag on entry
/// and on exit. A function added later that skips the guard fails here.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  final source = File(
    [
      'native/golpo_qjs.c',
      'packages/golpo_plugin_host/native/golpo_qjs.c',
    ].firstWhere((p) => File(p).existsSync()),
  ).readAsStringSync();

  test('every native function registered with the engine is a thin wrapper '
      'around guarded_native', () {
    final registrations = RegExp(
      r'JS_NewCFunction\w*\(\s*ctx,\s*(\w+)',
    ).allMatches(source).map((m) => m.group(1)!).toList()..sort();
    expect(registrations, ['host_member_fn', 'plugin_error_ctor']);
    for (final name in registrations) {
      final body = RegExp('static JSValue $name\\([^)]*\\)\\s*\\{([^}]*)\\}')
          .firstMatch(source);
      expect(body, isNotNull, reason: '$name is not defined as a wrapper');
      expect(body!.group(1), contains('return guarded_native('));
    }
  });

  test('no other way to define a native function or property accessor', () {
    for (final api in [
      'JS_NewCFunction(',
      'JS_SetPropertyFunctionList',
      'JS_DefinePropertyGetSet',
      'JS_NewCModule',
      'JS_AddModuleExport',
    ]) {
      expect(source, isNot(contains(api)), reason: api);
    }
  });

  test('the guard checks the limits on entry and on exit', () {
    final guard = RegExp(
      r'static JSValue guarded_native\([^)]*\)\s*\{(.*?)\n\}',
      dotAll: true,
    ).firstMatch(source)!.group(1)!;
    final entry = guard.indexOf('limits_tripped(sb)');
    final call = guard.indexOf('body(sb');
    final exit = guard.lastIndexOf('limits_tripped(sb)');
    expect(entry, greaterThanOrEqualTo(0));
    expect(entry, lessThan(call));
    expect(exit, greaterThan(call));
  });
}

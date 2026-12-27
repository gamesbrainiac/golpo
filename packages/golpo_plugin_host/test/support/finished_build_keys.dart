/// Compiled and run by `test/trust/development_key_test.dart`: prints the keys
/// that a finished (AOT, `dart.vm.product`) program trusts for the key file
/// given as argument, also when its caller claims a development build.
library;

import 'dart:io';

import 'package:golpo_plugin_host/src/trust/first_party_keys.dart';

void main(List<String> args) {
  final keyFile = File(args.single).readAsBytesSync();
  for (final keys in [
    FirstPartyKeys.ofApp(keyFile),
    FirstPartyKeys.ofApp(keyFile, productBuild: false),
  ]) {
    stdout.writeln([for (final k in keys.keys) k.keyId].join(' '));
  }
}

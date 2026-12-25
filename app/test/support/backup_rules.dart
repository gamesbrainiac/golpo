import 'dart:io';

/// Reads the Android backup rule files (run from `app/`) for the tests of
/// task LIB-119 and its BDD steps.
abstract final class BackupRules {
  static const secureFiles = [
    'FlutterSecureStorage.xml',
    'FlutterSecureKeyStorage.xml',
    'FlutterSecureStorageConfiguration.xml',
    'FlutterSecureStorageConfiguration:FlutterSecureStorage.xml',
  ];

  static String read(String name) =>
      File('android/app/src/main/res/xml/$name').readAsStringSync();

  /// Every `<exclude>` of [xml] as `domain/path`.
  static Set<String> excludes(String xml) =>
      RegExp(r'<exclude\s+domain="([^"]+)"\s+path="([^"]+)"\s*/>')
          .allMatches(xml)
          .map((m) => '${m.group(1)}/${m.group(2)}')
          .toSet();

  /// The rule sets by section: Auto Backup, cloud backup, device transfer.
  static Map<String, Set<String>> sections() {
    String inner(String xml, String tag) =>
        RegExp('<$tag>(.*?)</$tag>', dotAll: true).firstMatch(xml)!.group(1)!;
    final extraction = read('data_extraction_rules.xml');
    return {
      'backup_rules': excludes(read('backup_rules.xml')),
      'cloud-backup': excludes(inner(extraction, 'cloud-backup')),
      'device-transfer': excludes(inner(extraction, 'device-transfer')),
    };
  }
}

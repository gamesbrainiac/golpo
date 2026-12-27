// The address behind "Report a problem with this plugin" (open-store-plugins
// task 7.2, design D15): a stranger's name or version can change nothing but
// its own words in it.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_report_address.dart';
import 'package:golpo/platform/external_links/url_launcher_external_link_launcher.dart';
import 'package:golpo_core/golpo_core.dart' show CompanionTextLimits;
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show PluginReportLimits;

String _title(String name, String version) =>
    'Problem with plugin: `$name` `$version`';

String _body(String name, String version) =>
    'Plugin: `$name`\nVersion: `$version`\n\nWhat went wrong?\n\n'
    'Please leave out passwords, keys and other private details.';

/// Asserts that the address for [name] and [version] is the issues page with
/// exactly the fixed text around [shownName] and [shownVersion], and that the
/// real launcher takes it.
Uri _expectReport(
  String name,
  String? version, {
  required String shownName,
  required String shownVersion,
}) {
  final address = pluginReportAddress(name: name, version: version);
  expect('$address', startsWith('$pluginReportPage?title='));
  expect(address.host, 'github.com');
  expect(address.path, '/gamesbrainiac/golpo/issues/new');
  expect(address.fragment, isEmpty);
  expect(address.queryParametersAll, {
    'title': [_title(shownName, shownVersion)],
    'body': [_body(shownName, shownVersion)],
  });
  // Nothing but plain address characters is in the address itself.
  expect('$address', matches(RegExp(r"^[A-Za-z0-9:/?&=%._~!*'()-]+$")));
  expect(UrlLauncherExternalLinkLauncher.isLaunchable(address), isTrue);
  expect(
    '$address'.length,
    lessThanOrEqualTo(CompanionTextLimits.maxExternalUrlChars),
  );
  return address;
}

void main() {
  test('a normal plugin: the whole address, word for word', () {
    final address = _expectReport(
      'Example Books',
      '1.2.0',
      shownName: 'Example Books',
      shownVersion: '1.2.0',
    );
    expect(
      '$address',
      'https://github.com/gamesbrainiac/golpo/issues/new'
          '?title=Problem%20with%20plugin%3A%20%60Example%20Books%60%20%601.2.0%60'
          '&body=Plugin%3A%20%60Example%20Books%60%0AVersion%3A%20%601.2.0%60'
          '%0A%0AWhat%20went%20wrong%3F%0A%0A'
          'Please%20leave%20out%20passwords%2C%20keys%20and%20other%20private'
          '%20details.',
    );
  });

  group('a hostile name', () {
    final cases = <String, (String, String)>{
      'adds no field': ('a&body=x&labels=bug', 'a&body=x&labels=bug'),
      'ends no address': ('a#b?c=d;e/../..', 'a#b?c=d;e/../..'),
      'is not decoded twice': ('a%26body%3Dx%0A+b', 'a%26body%3Dx%0A+b'),
      'keeps to one line': (
        'a\nb\r\nc\u2028d\u2029e\u0085f\tg',
        'a b c d e f g',
      ),
      'cannot leave the quotation': ('a` @someone `b', 'a @someone b'),
      'mentions nobody': ('@someone', '@someone'),
      'has its Markdown quoted': (
        '![x](https://evil.test) <img src=x> #1',
        '![x](https://evil.test) <img src=x> #1',
      ),
      'ends in a backslash': (r'a\', r'a\'),
      'has no direction marks': (
        'a\u202Eb\u202Dc\u200Ed\u200Fe\u2066f\u2069g\u061Ch',
        'abcdefgh',
      ),
      'hides no text': (
        'a\u200Bb\u2060c\uFEFFd\u00ADe\u034Ff\u3164g\u{E0041}h\u{E0101}i\u2800j',
        'abc defghij',
      ),
      'has no controls, private-use characters or half surrogates': (
        'a\u0000b\u001Bc\u007Fd\uE000e\uD800f',
        'abcdef',
      ),
      'hides nothing in runs of joiners': (
        '\u200Da\u200D\u200C\u200D\uFE0F\uFE0Eb',
        'a\u200Db',
      ),
      'keeps the Bengali joiner': (
        '\u09B0\u200D\u09CD\u09AF',
        '\u09B0\u200D\u09CD\u09AF',
      ),
      'keeps emoji whole': (
        '\u2764\uFE0F\u200D\u{1F525} \u{1F468}\u200D\u{1F469}\u200D\u{1F467}',
        '\u2764\uFE0F\u200D\u{1F525} \u{1F468}\u200D\u{1F469}\u200D\u{1F467}',
      ),
      'with nothing to show is "unknown"': (' `\u200B\u202E\n` ', 'unknown'),
    };
    for (final MapEntry(key: what, value: (name, shown)) in cases.entries) {
      test(what, () {
        _expectReport(name, '1.2.0', shownName: shown, shownVersion: '1.2.0');
      });
      test('$what, as a version', () {
        final address = pluginReportAddress(name: 'Books', version: name);
        expect(address.queryParametersAll.keys, ['title', 'body']);
        expect(
          '`'.allMatches(address.queryParameters['title']!).length,
          4,
          reason: 'two quotations and no other backtick',
        );
        expect(UrlLauncherExternalLinkLauncher.isLaunchable(address), isTrue);
      });
    }
  });

  group('limits count what a person sees', () {
    const smile = '\u{1F600}';
    test('40 emoji stay whole', () {
      _expectReport(
        smile * 40,
        '1.2.0',
        shownName: smile * 40,
        shownVersion: '1.2.0',
      );
    });

    test('the 41st character is cut and the cut is shown', () {
      _expectReport(
        smile * 41,
        '1.2.0',
        shownName: '${smile * 39}\u2026',
        shownVersion: '1.2.0',
      );
      _expectReport(
        'b' * 5000,
        '1.2.0',
        shownName: '${'b' * 39}\u2026',
        shownVersion: '1.2.0',
      );
    });

    test('an overlong version is cut', () {
      _expectReport(
        'Books',
        '1.2.0-${'9' * 500}',
        shownName: 'Books',
        shownVersion: '1.2.0-${'9' * 25}\u2026',
      );
    });

    test('a missing version is "unknown"', () {
      _expectReport('Books', null, shownName: 'Books', shownVersion: 'unknown');
    });

    test('characters built from many code points are never split, and the '
        'address stays one the app opens', () {
      const family = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      final address = pluginReportAddress(
        name: family * 40,
        version: smile * 40,
      );
      final title = address.queryParameters['title']!;
      final name = RegExp('`([^`]*)`').firstMatch(title)!.group(1)!;
      expect(name, endsWith('\u2026'));
      expect(name.replaceAll(family, ''), '\u2026');
      expect(
        Uri.encodeComponent(name).length,
        lessThanOrEqualTo(PluginReportLimits.maxNameEncodedChars),
      );
      expect(UrlLauncherExternalLinkLauncher.isLaunchable(address), isTrue);
      // One letter under a pile of accents is one character.
      final pile = pluginReportAddress(
        name: 'a${'\u0301' * 9000}',
        version: '1',
      );
      expect(UrlLauncherExternalLinkLauncher.isLaunchable(pile), isTrue);
    });

    test('the largest possible address is still opened', () {
      final fixed = '${pluginReportAddress(name: 'x', version: 'x')}'.length;
      expect(
        fixed -
            4 +
            2 * PluginReportLimits.maxNameEncodedChars +
            2 * PluginReportLimits.maxVersionEncodedChars,
        lessThanOrEqualTo(CompanionTextLimits.maxExternalUrlChars),
      );
    });
  });

  // The form this address opens would show an issue template of this
  // repository, also to people who came from the store edition.
  group('issue templates name no other way to get the app', () {
    test('the templates of this repository', () {
      final root = Directory.current.absolute.parent;
      expect(
        File('${root.path}/.fvmrc').existsSync(),
        isTrue,
        reason: 'the test runs in app/',
      );
      expect(_templateFindings(root), isEmpty);
    });

    test('a planted template is found', () {
      final root = Directory.systemTemp.createTempSync('golpo-templates');
      addTearDown(() => root.deleteSync(recursive: true));
      void plant(String path, String text) => File('${root.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      plant('.github/ISSUE_TEMPLATE/fine.md', 'What went wrong?');
      expect(_templateFindings(root), isEmpty);
      plant('.github/ISSUE_TEMPLATE/bug.md', 'Are you on the Open\nEdition?');
      plant(
        '.github/ISSUE_TEMPLATE/config.yml',
        'contact_links:\n- url: https://github.com/x/golpo-releases',
      );
      plant('.github/ISSUE_TEMPLATE/deep/a.yaml', 'Get it from AltStore');
      plant('.github/issue_template.md', 'Download the APK');
      plant('docs/ISSUE_TEMPLATE.md', 'See github.com/x/y/releases');
      expect(_templateFindings(root), hasLength(5));
    });
  });
}

final _otherWays = RegExp(
  r'open[\s_-]+(edition|flavou?r|version|build)|golpo[\s_-]+open|'
  r'golpo-releases|/releases\b|\bapk\b|\bipa\b|altstore|sidestore|'
  r'side-?load|f-?droid|obtainium|testflight',
  caseSensitive: false,
);

/// The issue templates below [root], in every place GitHub reads them, that
/// mention the open edition or another way to get the app.
List<String> _templateFindings(Directory root) => [
  for (final folder in ['', '.github', 'docs'])
    if (Directory('${root.path}/$folder') case final dir when dir.existsSync())
      for (final entry in dir.listSync(followLinks: false))
        if (entry.uri.pathSegments
            .lastWhere((s) => s.isNotEmpty)
            .toLowerCase()
            .startsWith('issue_template'))
          for (final file in [
            if (entry is File) entry,
            if (entry is Directory)
              ...entry.listSync(recursive: true).whereType<File>(),
          ])
            if (_otherWays.hasMatch(file.readAsStringSync())) file.path,
];

/// Checks of ACCEPTED input that share no code with the parsers under test:
/// a second, deliberately plain reading of the documented rules, so that a
/// parser which wrongly accepts is found as well as one which crashes.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/install/package_staging.dart'
    show isFlatPackageFileName;

/// Why [bytes] is not strict manifest JSON per the documented rules (RFC 8259
/// in strict UTF-8, no BOM, no duplicate keys, no lone surrogate escapes,
/// integers within 2^53 - 1, finite numbers, depth at most 32, at most 256
/// KB, top level an object), or null when it is. Iterative: it never
/// recurses, whatever the nesting.
String? strictJsonProblem(List<int> bytes) {
  if (bytes.length > 256 * 1024) return 'larger than 256 KB';
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return 'byte order mark';
  }
  final String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException catch (e) {
    return 'not strict UTF-8: ${e.message}';
  }
  return _JsonScan(text).run();
}

class _JsonScan {
  _JsonScan(this.s);
  final String s;
  int i = 0;

  String? run() {
    try {
      _ws();
      if (i >= s.length || s[i] != '{') return 'top level is not an object';
      _value();
      _ws();
      if (i != s.length) return 'data after the top-level value';
      return null;
    } on _Bad catch (e) {
      return '${e.why} at ${e.at}';
    }
  }

  void _ws() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        i++;
      } else {
        break;
      }
    }
  }

  Never _fail(String why) => throw _Bad(why, i);

  // Iterative walk: a stack of open containers, each with its key set.
  void _value() {
    final stack = <Set<String>?>[]; // null for an array, a key set for objects
    while (true) {
      _ws();
      if (i >= s.length) _fail('unexpected end');
      final c = s[i];
      if (c == '{') {
        i++;
        if (stack.length >= 32) _fail('nesting deeper than 32');
        stack.add(<String>{});
        _ws();
        if (i < s.length && s[i] == '}') {
          i++;
          stack.removeLast();
          if (_closed(stack)) return;
          continue;
        }
        _key(stack.last!);
        continue;
      }
      if (c == '[') {
        i++;
        if (stack.length >= 32) _fail('nesting deeper than 32');
        stack.add(null);
        _ws();
        if (i < s.length && s[i] == ']') {
          i++;
          stack.removeLast();
          if (_closed(stack)) return;
          continue;
        }
        continue;
      }
      _scalar();
      if (_closed(stack)) return;
    }
  }

  /// After a value finished: consumes separators and closers. True when the
  /// whole top-level value is complete; false when another value follows
  /// (the next key, if any, has been read).
  bool _closed(List<Set<String>?> stack) {
    while (stack.isNotEmpty) {
      _ws();
      if (i >= s.length) _fail('unexpected end');
      final c = s[i];
      final top = stack.last;
      if (c == ',') {
        i++;
        if (top != null) {
          _ws();
          _key(top);
        }
        return false;
      }
      if (top == null && c == ']') {
        i++;
        stack.removeLast();
        continue;
      }
      if (top != null && c == '}') {
        i++;
        stack.removeLast();
        continue;
      }
      _fail('unexpected "$c"');
    }
    return true;
  }

  void _key(Set<String> keys) {
    if (i >= s.length || s[i] != '"') _fail('object key expected');
    final k = _string();
    if (!keys.add(k)) _fail('duplicate key "$k"');
    _ws();
    if (i >= s.length || s[i] != ':') _fail('":" expected');
    i++;
  }

  String _string() {
    i++; // opening quote
    final b = StringBuffer();
    while (true) {
      if (i >= s.length) _fail('unterminated string');
      final c = s.codeUnitAt(i);
      if (c == 0x22) {
        i++;
        return b.toString();
      }
      if (c < 0x20) _fail('control character in a string');
      if (c == 0x5C) {
        i++;
        if (i >= s.length) _fail('unterminated escape');
        final e = s[i];
        switch (e) {
          case '"' || '\\' || '/':
            b.write(e);
          case 'b':
            b.writeCharCode(8);
          case 'f':
            b.writeCharCode(12);
          case 'n':
            b.writeCharCode(10);
          case 'r':
            b.writeCharCode(13);
          case 't':
            b.writeCharCode(9);
          case 'u':
            final unit = _hex4(i + 1);
            i += 4;
            if (unit >= 0xD800 && unit <= 0xDBFF) {
              if (i + 2 < s.length && s[i + 1] == '\\' && s[i + 2] == 'u') {
                final low = _hex4(i + 3);
                if (low >= 0xDC00 && low <= 0xDFFF) {
                  i += 6;
                  b
                    ..writeCharCode(unit)
                    ..writeCharCode(low);
                  break;
                }
              }
              _fail('lone surrogate escape');
            }
            if (unit >= 0xDC00 && unit <= 0xDFFF) {
              _fail('lone surrogate escape');
            }
            b.writeCharCode(unit);
          default:
            _fail('bad escape \\$e');
        }
        i++;
        continue;
      }
      b.writeCharCode(c);
      i++;
    }
  }

  int _hex4(int at) {
    if (at + 4 > s.length) _fail('short \\u escape');
    final v = int.tryParse(s.substring(at, at + 4), radix: 16);
    if (v == null ||
        !RegExp(r'^[0-9a-fA-F]{4}$').hasMatch(s.substring(at, at + 4))) {
      _fail('bad \\u escape');
    }
    return v;
  }

  static final _number = RegExp(
    r'-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?',
  );

  void _scalar() {
    final c = s[i];
    if (c == '"') {
      _string();
      return;
    }
    for (final lit in const ['true', 'false', 'null']) {
      if (s.startsWith(lit, i)) {
        i += lit.length;
        return;
      }
    }
    final m = _number.matchAsPrefix(s, i);
    if (m == null) _fail('unexpected "$c"');
    final text = m.group(0)!;
    i = m.end;
    if (m.group(2) == null && m.group(3) == null) {
      final n = BigInt.parse(text);
      if (n.abs() > BigInt.from(9007199254740991)) {
        _fail('integer beyond 2^53 - 1');
      }
    } else if (!double.parse(text).isFinite) {
      _fail('number is not finite');
    }
  }
}

class _Bad implements Exception {
  _Bad(this.why, this.at);
  final String why;
  final int at;
}

/// Problems with a manifest the parser ACCEPTED (full validation), read from
/// the documented limits; empty when none.
List<String> acceptedManifestProblems(PluginManifest m) {
  final p = <String>[];
  int len(String x) => x.runes.length;
  if (len(m.id) < ManifestLimits.idMinLength ||
      len(m.id) > ManifestLimits.idMaxLength) {
    p.add('id length ${len(m.id)}');
  }
  if (len(m.name) > ManifestLimits.nameMaxLength) {
    p.add('name length ${len(m.name)}');
  }
  if (len(m.description) > ManifestLimits.descriptionMaxLength) {
    p.add('description length ${len(m.description)}');
  }
  if (len(m.author.name) > ManifestLimits.authorNameMaxLength) {
    p.add('author name length ${len(m.author.name)}');
  }
  if (m.settings.length > ManifestLimits.maxSettings) {
    p.add('${m.settings.length} settings');
  }
  for (final s in m.settings) {
    if (len(s.label) > ManifestLimits.settingLabelMaxLength) {
      p.add('setting label length ${len(s.label)}');
    }
    if (len(s.key) > ManifestLimits.settingKeyMaxLength) {
      p.add('setting key length ${len(s.key)}');
    }
    if (s.options.length > ManifestLimits.maxOptions) {
      p.add('${s.options.length} options');
    }
    for (final o in s.options) {
      if (len(o.value) > ManifestLimits.optionValueMaxLength) {
        p.add('option value length ${len(o.value)}');
      }
    }
  }
  // File names and hashes of the bundle and icon are checked by the archive
  // reader and the integrity check, not by the manifest parser.
  return p;
}

/// Problems with a staged package the reader ACCEPTED, found without the
/// reader's own code paths: limits, names, sizes, hashes on disk.
List<String> acceptedPackageProblems(
  StagedPackage staged,
  Uint8List archive,
  Directory base,
) {
  final p = <String>[];
  if (archive.length > maxArchiveBytes) {
    p.add('archive of ${archive.length} bytes is over $maxArchiveBytes');
  }
  if (staged.files.length > maxArchiveEntries) {
    p.add('${staged.files.length} files, limit $maxArchiveEntries');
  }
  final names = <String>{};
  var total = 0;
  for (final f in staged.files) {
    if (!names.add(f.name.toLowerCase())) p.add('duplicate name ${f.name}');
    if (f.name != manifestEntryName &&
        f.name != signatureEntryName &&
        !isFlatPackageFileName(f.name)) {
      p.add('unsafe staged name ${f.name}');
    }
    total += f.size;
    final limit = switch (f.role) {
      StagedRole.manifest => 256 * 1024,
      StagedRole.bundle => maxPackageBytes,
      StagedRole.icon => maxIconBytes,
      StagedRole.signature => maxSignatureBytes,
    };
    if (f.size > limit) p.add('${f.name} is ${f.size} bytes, limit $limit');
    if (!f.path.startsWith(staged.directory.path)) {
      p.add('${f.name} is staged outside its directory: ${f.path}');
    }
  }
  if (total > maxPackageBytes) p.add('$total bytes, limit $maxPackageBytes');
  final roles = staged.files.map((f) => f.role).toList();
  if (roles.where((r) => r == StagedRole.manifest).length != 1 ||
      roles.where((r) => r == StagedRole.bundle).length != 1) {
    p.add('roles $roles');
  }
  final problem = strictJsonProblem(staged.manifestBytes);
  if (problem != null) p.add('accepted manifest: $problem');
  if (!staged.directory.path.startsWith(base.resolveSymbolicLinksSync())) {
    p.add('staging directory ${staged.directory.path} is outside the base');
  }
  return p;
}

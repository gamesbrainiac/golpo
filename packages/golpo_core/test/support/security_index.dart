/// What `test/security/companion_security_index_test.dart` reads to prove
/// that the security tests of companion texts are complete
/// (add-companion-texts task 5.4): the security scenarios of the specs, and
/// the uses of hostile files in the tests with the tags around them. Both
/// come from the files themselves; nothing here lists a case or a scenario.
library;

import 'dart:io';

// ---------------------------------------------------------------------------
// Security scenarios of a spec.

/// One `#### Scenario:` of a spec file.
typedef SpecScenario = ({String requirement, String name, String text});

/// The scenarios of a spec, in order, each with its requirement and steps.
List<SpecScenario> specScenarios(String spec) {
  const requirementMark = '### Requirement: ';
  const scenarioMark = '#### Scenario: ';
  final out = <SpecScenario>[];
  var requirement = '';
  String? name;
  final text = StringBuffer();
  void close() {
    final n = name;
    if (n != null) {
      out.add((requirement: requirement, name: n, text: '$text'));
    }
    name = null;
    text.clear();
  }

  for (final line in spec.split('\n')) {
    if (line.startsWith('#')) close();
    if (line.startsWith(requirementMark)) {
      requirement = line.substring(requirementMark.length).trim();
    } else if (line.startsWith(scenarioMark)) {
      name = line.substring(scenarioMark.length).trim();
    } else if (name != null) {
      text.writeln(line);
    }
  }
  close();
  return out;
}

/// A requirement that is about security as a whole: all its scenarios count.
final _securityRequirement = RegExp('safety|DRM|never executed');

/// The words a spec uses when a file, a book or a plugin's answer is hostile
/// or refused. A scenario that says one of them is a security scenario.
final _securityWording = RegExp(
  r'\brejects it\b|\b(?:is|are) rejected\b|\bfile is discarded\b|'
  r'\bcut off\b|\bunsafe\b|\bhostile\b|\bmalicious\b|(?<!non-)\bDRM-protected\b|'
  r'content ?key|\bscripts?\b|\bnetwork request|\bfull address\b',
  caseSensitive: false,
);

bool isSecurityScenario(SpecScenario s) =>
    _securityRequirement.hasMatch(s.requirement) ||
    _securityWording.hasMatch('${s.name}\n${s.text}');

// ---------------------------------------------------------------------------
// Dart tests: calls, tags and names.

enum _Kind { word, string, mark }

typedef _Token = ({_Kind kind, String value, int at});

/// Just enough Dart: comments are dropped, a string is one token, and the
/// code in its `${...}` follows it.
List<_Token> _lex(String src) {
  final out = <_Token>[];
  final word = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

  late int Function(int from, {required bool nested}) code;

  int string(int from, {required bool raw}) {
    final quote = src[from];
    final close = src.startsWith(quote * 3, from) ? quote * 3 : quote;
    final value = StringBuffer();
    final at = out.length;
    var i = from + close.length;
    while (i < src.length && !src.startsWith(close, i)) {
      if (!raw && src[i] == r'\') {
        value.write(src.substring(i, (i + 2).clamp(0, src.length)));
        i += 2;
      } else if (!raw && src.startsWith(r'${', i)) {
        i = code(i + 2, nested: true);
      } else {
        value.write(src[i++]);
      }
    }
    out.insert(at, (kind: _Kind.string, value: '$value', at: from));
    return i + close.length;
  }

  code = (from, {required nested}) {
    var depth = 0;
    var i = from;
    while (i < src.length) {
      final c = src[i];
      if (src.startsWith('//', i)) {
        final end = src.indexOf('\n', i);
        i = end < 0 ? src.length : end;
      } else if (src.startsWith('/*', i)) {
        final end = src.indexOf('*/', i);
        i = end < 0 ? src.length : end + 2;
      } else if (c == "'" || c == '"') {
        i = string(i, raw: false);
      } else if (c == 'r' &&
          i + 1 < src.length &&
          (src[i + 1] == "'" || src[i + 1] == '"')) {
        i = string(i + 1, raw: true);
      } else if (word.matchAsPrefix(src, i) case final m?) {
        out.add((kind: _Kind.word, value: m[0]!, at: i));
        i = m.end;
      } else {
        if (c == '{') depth++;
        if (c == '}' && depth-- == 0 && nested) return i + 1;
        if (c.trim().isNotEmpty) {
          out.add((kind: _Kind.mark, value: c, at: i));
        }
        i++;
      }
    }
    return i;
  };
  code(0, nested: false);
  return out;
}

/// A `test`, `testWidgets` or `group` call: tokens [from] to [to].
typedef _Call = ({int from, int to, String title, bool tagged, bool skipped});

/// One Dart test file, read for the `security` tag.
final class TestSource {
  TestSource(this.path, String source)
    : _source = source,
      _tokens = _lex(source) {
    _readTags();
    _readCalls();
    _readImports();
  }

  final String path;
  final String _source;
  final List<_Token> _tokens;
  final _calls = <_Call>[];
  final _imports = <(int, int)>[];
  bool _fileTagged = false;
  bool _fileSkipped = false;

  /// Whether the file carries `@Tags(['security'])`.
  bool get fileTagged => _fileTagged;

  /// Whether the code (not a comment) names [word].
  bool names(String word) =>
      _tokens.any((t) => t.kind == _Kind.word && t.value == word);

  /// Whether the code names [word] more often than to declare it.
  bool uses(String word) =>
      _tokens.where((t) => t.kind == _Kind.word && t.value == word).length > 1;

  /// Whether a string says [text] (plugin code in a test is a string).
  bool quotes(String text) =>
      _tokens.any((t) => t.kind == _Kind.string && t.value.contains(text));

  /// The public names the file declares at its top level: functions,
  /// classes, constants.
  Set<String> get declarations {
    final out = <String>{};
    var i = 0;
    while (i < _tokens.length) {
      // One declaration: its name is the first word before a `(`, a `=` or,
      // after `class`, simply the next one.
      String? name;
      var expression = false;
      for (; i < _tokens.length; i++) {
        final t = _tokens[i];
        if (t.kind == _Kind.word && name == null) {
          if (t.value == 'class') name = _tokens[i + 1].value;
          if (_isMark(i + 1, '(') || _isMark(i + 1, '=')) name = t.value;
        }
        if (_isMark(i, '=')) expression = true;
        if (_isMark(i, ';')) break;
        if (t.kind == _Kind.mark && '([{'.contains(t.value)) {
          i = _closing(i);
          if (_isMark(i, '}') && !expression) break;
        }
      }
      i++;
      if (name != null && !name.startsWith('_')) out.add(name);
    }
    return out;
  }

  /// Why each use of [words], and each title that says "hostile" when
  /// [titles] is set, is not run by `--tags security`: one line per problem.
  List<String> untagged({Set<String> words = const {}, bool titles = false}) {
    final problems = <String>[];
    for (var i = 0; i < _tokens.length; i++) {
      final t = _tokens[i];
      if (t.kind != _Kind.word || !words.contains(t.value)) continue;
      if (_imports.any((r) => r.$1 < i && i < r.$2)) continue;
      final around = _calls.where((c) => c.from <= i && i <= c.to);
      _judge(problems, 'uses ${t.value}', t.at, around);
    }
    if (titles) {
      for (final call in _calls) {
        if (!call.title.toLowerCase().contains('hostile')) continue;
        final around = _calls.where(
          (c) => c.from <= call.from && call.to <= c.to,
        );
        _judge(
          problems,
          'is called "${call.title}"',
          _tokens[call.from].at,
          around,
        );
      }
    }
    return problems;
  }

  void _judge(
    List<String> problems,
    String what,
    int at,
    Iterable<_Call> around,
  ) {
    final where =
        '$path:${'\n'.allMatches(_source.substring(0, at)).length + 1}';
    if (!_fileTagged && !around.any((c) => c.tagged)) {
      problems.add('$where $what without the security tag');
    } else if (_fileSkipped || around.any((c) => c.skipped)) {
      problems.add('$where $what in a skipped test');
    }
  }

  bool _isMark(int i, String mark) =>
      i >= 0 &&
      i < _tokens.length &&
      _tokens[i].kind == _Kind.mark &&
      _tokens[i].value == mark;

  /// The token that closes the bracket at [open].
  int _closing(int open) {
    var depth = 0;
    for (var i = open; i < _tokens.length; i++) {
      if (_tokens[i].kind != _Kind.mark) continue;
      if ('([{'.contains(_tokens[i].value)) depth++;
      if (')]}'.contains(_tokens[i].value) && --depth == 0) return i;
    }
    return _tokens.length - 1;
  }

  bool _saysSecurity(int from, int to) => _tokens
      .sublist(from, to)
      .any((t) => t.kind == _Kind.string && t.value == 'security');

  void _readTags() {
    for (var i = 1; i < _tokens.length; i++) {
      if (!_isMark(i - 1, '@')) continue;
      if (_tokens[i].value == 'Tags') {
        _fileTagged |= _saysSecurity(i, _closing(i + 1));
      }
      if (_tokens[i].value == 'Skip') _fileSkipped = true;
    }
  }

  void _readCalls() {
    const names = {'test', 'testWidgets', 'group'};
    for (var i = 0; i < _tokens.length; i++) {
      if (_tokens[i].kind != _Kind.word || !names.contains(_tokens[i].value)) {
        continue;
      }
      if (!_isMark(i + 1, '(') || _isMark(i - 1, '.')) continue;
      final to = _closing(i + 1);
      final title = StringBuffer();
      for (var k = i + 2; k < to && _tokens[k].kind == _Kind.string; k++) {
        title.write(_tokens[k].value);
      }
      var tagged = false;
      var skipped = false;
      var depth = 0;
      for (var k = i + 1; k < to; k++) {
        final t = _tokens[k];
        if (t.kind == _Kind.mark) {
          if ('([{'.contains(t.value)) depth++;
          if (')]}'.contains(t.value)) depth--;
        }
        if (depth != 1 || t.kind != _Kind.word || !_isMark(k + 1, ':')) {
          continue;
        }
        if (t.value == 'tags') {
          final end = _isMark(k + 2, '[') ? _closing(k + 2) : k + 3;
          tagged = _saysSecurity(k + 2, end);
        }
        if (t.value == 'skip') skipped = _tokens[k + 2].value != 'false';
      }
      _calls.add((
        from: i,
        to: to,
        title: '$title',
        tagged: tagged,
        skipped: skipped,
      ));
    }
  }

  void _readImports() {
    for (var i = 0; i < _tokens.length; i++) {
      final v = _tokens[i].value;
      if (_tokens[i].kind != _Kind.word || (v != 'import' && v != 'export')) {
        continue;
      }
      if (i > 0 && !_isMark(i - 1, ';')) continue;
      var end = i;
      while (end < _tokens.length && !_isMark(end, ';')) {
        end++;
      }
      _imports.add((i, end));
    }
  }
}

/// Every `*.dart` file below [directory], sorted; empty when it is missing.
List<File> dartFilesBelow(Directory directory) => directory.existsSync()
    ? ([
        for (final e in directory.listSync(recursive: true))
          if (e is File && e.path.endsWith('.dart')) e,
      ]..sort((a, b) => a.path.compareTo(b.path)))
    : const [];

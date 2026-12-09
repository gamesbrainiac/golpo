/// Shared step registry for the pure-Dart Gherkin runner.
library;

import 'dart:async';

/// State shared by the steps of one scenario. A fresh instance is created for
/// every scenario.
class ScenarioContext {
  ScenarioContext({this.tags = const {}});

  /// Tags of the running scenario (feature tags included).
  final Set<String> tags;

  /// Free-form per-scenario state for steps to share.
  final Map<String, Object?> state = {};

  /// Doc string attached to the step being executed, if any.
  String? docString;

  /// Data table attached to the step being executed, if any (rows of cells,
  /// header row included).
  List<List<String>>? table;

  Object? operator [](String key) => state[key];

  void operator []=(String key, Object? value) => state[key] = value;
}

/// A step implementation. [args] holds the captured values: `String` for
/// `{string}` and `{word}`, `int` for `{int}`, `double` for `{double}`, and
/// `String?` capture groups for a RegExp pattern.
typedef StepHandler = FutureOr<void> Function(
  ScenarioContext ctx,
  List<Object?> args,
);

class StepDefinition {
  StepDefinition._(
    this.description,
    this._regExp,
    this._converters,
    this.handler,
  );

  /// The pattern as written, used in diagnostics.
  final String description;
  final RegExp _regExp;
  final List<Object? Function(String)> _converters;
  final StepHandler handler;

  /// Returns the converted arguments when [text] matches, otherwise null.
  List<Object?>? match(String text) {
    final m = _regExp.firstMatch(text);
    if (m == null) return null;
    final args = <Object?>[];
    if (_converters.isEmpty) {
      for (var g = 1; g <= m.groupCount; g++) {
        args.add(m.group(g));
      }
      return args;
    }
    var group = 1;
    for (final convert in _converters) {
      // {string} uses two alternative groups (double or single quoted).
      if (identical(convert, _stringMarker)) {
        args.add(m.group(group) ?? m.group(group + 1) ?? '');
        group += 2;
      } else {
        args.add(convert(m.group(group)!));
        group += 1;
      }
    }
    return args;
  }
}

Object? _stringMarker(String s) => s;

class StepRegistry {
  final List<StepDefinition> _definitions = [];

  List<StepDefinition> get definitions => List.unmodifiable(_definitions);

  /// Registers a step. [pattern] is a cucumber-expression-like [String]
  /// (`{string}`, `{int}`, `{double}`, `{word}`) or a [RegExp]. The keyword
  /// (Given/When/Then) is not part of the match.
  void define(Pattern pattern, StepHandler handler) {
    if (pattern is RegExp) {
      _definitions.add(
        StepDefinition._(pattern.pattern, pattern, const [], handler),
      );
    } else if (pattern is String) {
      _definitions.add(_compile(pattern, handler));
    } else {
      throw ArgumentError.value(pattern, 'pattern', 'Use a String or RegExp');
    }
  }

  void given(Pattern pattern, StepHandler handler) => define(pattern, handler);

  void when(Pattern pattern, StepHandler handler) => define(pattern, handler);

  void then(Pattern pattern, StepHandler handler) => define(pattern, handler);

  /// All definitions whose pattern matches [text], with their arguments.
  List<(StepDefinition, List<Object?>)> matches(String text) => [
    for (final d in _definitions)
      if (d.match(text) case final args?) (d, args),
  ];

  static StepDefinition _compile(String expression, StepHandler handler) {
    final converters = <Object? Function(String)>[];
    final buf = StringBuffer('^');
    var last = 0;
    for (final m in RegExp(r'\{(\w+)\}').allMatches(expression)) {
      buf.write(RegExp.escape(expression.substring(last, m.start)));
      switch (m[1]) {
        case 'string':
          buf.write('(?:"([^"]*)"|\'([^\']*)\')');
          converters.add(_stringMarker);
        case 'int':
          buf.write(r'(-?\d+)');
          converters.add(int.parse);
        case 'double':
          buf.write(r'(-?\d+(?:\.\d+)?|-?\.\d+)');
          converters.add(double.parse);
        case 'word':
          buf.write(r'(\S+)');
          converters.add((s) => s);
        default:
          throw ArgumentError.value(
            expression,
            'expression',
            'Unknown parameter type {${m[1]}}',
          );
      }
      last = m.end;
    }
    buf
      ..write(RegExp.escape(expression.substring(last)))
      ..write(r'$');
    return StepDefinition._(
      expression,
      RegExp(buf.toString()),
      converters,
      handler,
    );
  }
}

/// Suggests a step definition snippet for undefined step [text].
String stepSnippet(String text) {
  final expr = text
      .replaceAllMapped(RegExp('"[^"]*"|\'[^\']*\''), (_) => '{string}')
      .replaceAllMapped(
        RegExp(r'(?<![\w.])-?\d+\.\d+(?![\w.])'),
        (_) => '{double}',
      )
      .replaceAllMapped(RegExp(r'(?<![\w.])-?\d+(?![\w.])'), (_) => '{int}')
      .replaceAll("'", r"\'");
  return "registry.define('$expr', (ctx, args) {\n"
      "  throw UnimplementedError('pending');\n"
      '});';
}

/// A small Gherkin parser covering the subset used by Golpo feature files.
library;

/// Thrown when a feature file cannot be parsed.
class GherkinParseException implements Exception {
  GherkinParseException(this.file, this.line, this.message);

  final String file;
  final int line;
  final String message;

  @override
  String toString() => '$file:$line: $message';
}

/// One step of a scenario, with its optional doc string and data table.
class GherkinStep {
  const GherkinStep({
    required this.keyword,
    required this.text,
    required this.line,
    this.docString,
    this.table,
  });

  final String keyword;
  final String text;
  final int line;
  final String? docString;
  final List<List<String>>? table;

  GherkinStep substitute(Map<String, String> values) => GherkinStep(
    keyword: keyword,
    text: _substitute(text, values),
    line: line,
    docString: docString == null ? null : _substitute(docString!, values),
    table: table
        ?.map((row) => row.map((c) => _substitute(c, values)).toList())
        .toList(),
  );
}

/// A runnable scenario: background steps are already prepended, outlines are
/// already expanded to one scenario per example row, tags are inherited.
class GherkinScenario {
  const GherkinScenario({
    required this.name,
    required this.line,
    required this.tags,
    required this.steps,
  });

  final String name;
  final int line;
  final Set<String> tags;
  final List<GherkinStep> steps;
}

class GherkinFeature {
  const GherkinFeature({
    required this.name,
    required this.file,
    required this.tags,
    required this.scenarios,
  });

  final String name;
  final String file;
  final Set<String> tags;
  final List<GherkinScenario> scenarios;
}

String _substitute(String input, Map<String, String> values) =>
    input.replaceAllMapped(RegExp(r'<([^<>]+)>'), (m) => values[m[1]] ?? m[0]!);

const List<String> _stepKeywords = ['Given', 'When', 'Then', 'And', 'But', '*'];

class _RawScenario {
  _RawScenario(this.name, this.line, this.tags, {required this.isOutline});

  final String name;
  final int line;
  final Set<String> tags;
  final bool isOutline;
  final List<GherkinStep> steps = [];
  final List<_Examples> examples = [];
}

class _Examples {
  _Examples(this.tags, this.line);

  final Set<String> tags;
  final int line;
  List<String>? header;
  final List<(int, List<String>)> rows = [];
}

/// Parses [source] (the content of the feature file at [file]).
GherkinFeature parseFeature(String source, {required String file}) {
  final lines = source.split(RegExp(r'\r?\n'));
  Never fail(int line, String message) =>
      throw GherkinParseException(file, line, message);

  String? featureName;
  final featureTags = <String>{};
  final background = <GherkinStep>[];
  final raw = <_RawScenario>[];
  var pendingTags = <String>{};

  _RawScenario? scenario;
  _Examples? examples;
  var inBackground = false;
  var sawBackground = false;
  List<GherkinStep> target() => inBackground ? background : scenario!.steps;

  var i = 0;
  while (i < lines.length) {
    final lineNo = i + 1;
    final line = lines[i].trim();
    i++;
    if (line.isEmpty || line.startsWith('#')) continue;

    if (line.startsWith('@')) {
      for (final tag in line.split(RegExp(r'\s+'))) {
        if (tag.startsWith('#')) break;
        if (!tag.startsWith('@') || tag.length == 1) {
          fail(lineNo, 'Invalid tag "$tag"');
        }
        pendingTags.add(tag);
      }
      continue;
    }

    if (line.startsWith('Feature:')) {
      if (featureName != null) fail(lineNo, 'Only one Feature is allowed');
      featureName = line.substring('Feature:'.length).trim();
      featureTags.addAll(pendingTags);
      pendingTags = {};
      continue;
    }
    if (featureName == null) {
      fail(lineNo, 'Expected "Feature:" but found "$line"');
    }

    if (line.startsWith('Background:')) {
      if (sawBackground || raw.isNotEmpty) {
        fail(lineNo, 'Background must come once, before any scenario');
      }
      sawBackground = inBackground = true;
      scenario = null;
      examples = null;
      pendingTags = {};
      continue;
    }
    final isOutline = line.startsWith('Scenario Outline:');
    if (isOutline ||
        line.startsWith('Scenario:') ||
        line.startsWith('Example:')) {
      final name = line.substring(line.indexOf(':') + 1).trim();
      scenario = _RawScenario(name, lineNo, {
        ...featureTags,
        ...pendingTags,
      }, isOutline: isOutline);
      raw.add(scenario);
      pendingTags = {};
      inBackground = false;
      examples = null;
      continue;
    }
    if (line.startsWith('Examples:') || line.startsWith('Scenarios:')) {
      if (scenario == null || !scenario.isOutline) {
        fail(lineNo, 'Examples are only allowed in a Scenario Outline');
      }
      examples = _Examples(pendingTags, lineNo);
      scenario.examples.add(examples);
      pendingTags = {};
      continue;
    }
    if (pendingTags.isNotEmpty) {
      fail(lineNo, 'Tags must be followed by Feature, Scenario or Examples');
    }

    if (line.startsWith('|')) {
      final cells = _splitRow(line);
      if (examples != null) {
        if (examples.header == null) {
          examples.header = cells;
        } else {
          if (cells.length != examples.header!.length) {
            fail(
              lineNo,
              'Examples row has ${cells.length} cells, expected '
              '${examples.header!.length}',
            );
          }
          examples.rows.add((lineNo, cells));
        }
        continue;
      }
      final steps = (scenario == null && !inBackground) ? null : target();
      if (steps == null || steps.isEmpty) {
        fail(lineNo, 'Data table must follow a step');
      }
      final last = steps.removeLast();
      steps.add(
        GherkinStep(
          keyword: last.keyword,
          text: last.text,
          line: last.line,
          docString: last.docString,
          table: [...?last.table, cells],
        ),
      );
      continue;
    }

    if (line.startsWith('"""') || line.startsWith('```')) {
      final fence = line.substring(0, 3);
      final indent = lines[i - 1].length - lines[i - 1].trimLeft().length;
      final body = <String>[];
      var closed = false;
      while (i < lines.length) {
        final l = lines[i];
        i++;
        if (l.trim() == fence) {
          closed = true;
          break;
        }
        body.add(
          l.length >= indent && l.substring(0, indent).trim().isEmpty
              ? l.substring(indent)
              : l.trimLeft(),
        );
      }
      if (!closed) fail(lineNo, 'Doc string is never closed');
      final steps = (scenario == null && !inBackground) ? null : target();
      if (steps == null || steps.isEmpty) {
        fail(lineNo, 'Doc string must follow a step');
      }
      final last = steps.removeLast();
      steps.add(
        GherkinStep(
          keyword: last.keyword,
          text: last.text,
          line: last.line,
          docString: body.join('\n'),
          table: last.table,
        ),
      );
      continue;
    }

    final keyword = _stepKeywords
        .where((k) => line == k || line.startsWith('$k '))
        .firstOrNull;
    if (keyword != null) {
      if (scenario == null && !inBackground) {
        fail(lineNo, 'Step "$line" is outside a Scenario or Background');
      }
      target().add(
        GherkinStep(
          keyword: keyword,
          text: line.substring(keyword.length).trim(),
          line: lineNo,
        ),
      );
      continue;
    }

    // Free-form description text is only allowed before the first section.
    if (scenario == null && !inBackground) continue;
    fail(lineNo, 'Unexpected line "$line"');
  }

  if (featureName == null) fail(1, 'No "Feature:" found');
  if (pendingTags.isNotEmpty) {
    fail(lines.length, 'Tags at end of file are not followed by anything');
  }

  final scenarios = <GherkinScenario>[];
  for (final s in raw) {
    if (!s.isOutline) {
      scenarios.add(
        GherkinScenario(
          name: s.name,
          line: s.line,
          tags: s.tags,
          steps: [...background, ...s.steps],
        ),
      );
      continue;
    }
    if (s.examples.isEmpty) {
      fail(s.line, 'Scenario Outline "${s.name}" has no Examples');
    }
    var n = 0;
    for (final ex in s.examples) {
      final header = ex.header;
      if (header == null || ex.rows.isEmpty) {
        fail(ex.line, 'Examples of "${s.name}" need a header and a row');
      }
      for (final (rowLine, cells) in ex.rows) {
        n++;
        final values = {
          for (var c = 0; c < header.length; c++) header[c]: cells[c],
        };
        final name = _substitute(s.name, values);
        scenarios.add(
          GherkinScenario(
            name: name == s.name ? '$name (example $n)' : name,
            line: rowLine,
            tags: {...s.tags, ...ex.tags},
            steps: [
              ...background,
              ...s.steps.map((st) => st.substitute(values)),
            ],
          ),
        );
      }
    }
  }

  return GherkinFeature(
    name: featureName,
    file: file,
    tags: featureTags,
    scenarios: scenarios,
  );
}

List<String> _splitRow(String line) {
  final cells = <String>[];
  final buf = StringBuffer();
  var body = line.trim();
  body = body.substring(1);
  if (body.endsWith('|')) body = body.substring(0, body.length - 1);
  for (var i = 0; i < body.length; i++) {
    final ch = body[i];
    if (ch == r'\' && i + 1 < body.length) {
      final next = body[i + 1];
      if (next == '|') {
        buf.write('|');
        i++;
        continue;
      }
      if (next == 'n') {
        buf.write('\n');
        i++;
        continue;
      }
      if (next == r'\') {
        buf.write(r'\');
        i++;
        continue;
      }
    }
    if (ch == '|') {
      cells.add(buf.toString().trim());
      buf.clear();
    } else {
      buf.write(ch);
    }
  }
  cells.add(buf.toString().trim());
  return cells;
}

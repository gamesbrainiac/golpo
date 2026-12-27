// Unit tests of the tasks.md parser (FND-602). Fixtures only, plus one test over the repository's real files.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
  REPO_ROOT, boardId, compareBoard, formatComparison, formatError, loadPrefixes, parseBoardFile,
  parseRepository, parseTasksText, resolve,
} from '../parse.mjs';

const line = (num, text, dep = 'none', done = ' ') => `- [${done}] ${num} ${text} (verify: it passes; model: sonnet; depends: ${dep})`;
const doc = (...rows) => `# Tasks\n\n## 1. First\n\n${rows.join('\n')}\n`;
const parse = (text, ctx = {}) => parseTasksText(text, { file: 'f/tasks.md', change: 'bootstrap-foundation', prefix: 'FND', ...ctx });

test('a valid line gives every field and the board id', () => {
  const { tasks, errors } = parse(doc(line('1.2', 'Do the `thing` (really)', '1.1')));
  assert.deepEqual(errors, []); // parsing alone resolves nothing
  assert.equal(tasks.length, 1);
  const t = tasks[0];
  assert.equal(t.id, 'FND-102');
  assert.equal(t.change, 'bootstrap-foundation');
  assert.equal(t.section, 'First');
  assert.equal(t.number, 2);
  assert.equal(t.done, false);
  assert.equal(t.text, 'Do the `thing` (really)');
  assert.equal(t.verify, 'it passes');
  assert.equal(t.model, 'sonnet');
  assert.deepEqual(t.depends.map((d) => [d.change, d.group, d.number]), [['bootstrap-foundation', 1, 1]]);
});

test('board id: group then two-digit number', () => {
  assert.equal(boardId('FND', 2, 3), 'FND-203');
  assert.equal(boardId('PLG', 4, 23), 'PLG-423');
  assert.equal(boardId('REF', 7, 30), 'REF-730');
});

test('a done task ticks with x or X, and a verify with semicolons and parentheses parses', () => {
  const text = doc('- [x] 1.1 Big (verify: `a; b` (nested) passes; then more; model: opus; depends: none)', line('1.2', 'B', '1.1', 'X'));
  const { tasks, errors } = parse(text);
  assert.equal(errors.length, 0);
  assert.deepEqual(tasks.map((t) => t.done), [true, true]);
  assert.equal(tasks[0].verify, '`a; b` (nested) passes; then more');
  assert.equal(tasks[0].model, 'opus');
});

test('a missing metadata suffix names file and line', () => {
  const { errors } = parse(doc('- [ ] 1.1 No suffix here', line('1.2', 'ok')));
  assert.equal(errors.length, 1);
  assert.equal(formatError(errors[0]), 'f/tasks.md:5: Missing metadata suffix on task 1.1: expected "(verify: ...; model: haiku|sonnet|opus; depends: ...)"');
});

test('an unknown model is a missing suffix', () => {
  const { errors } = parse(doc('- [ ] 1.1 X (verify: v; model: gpt; depends: none)'));
  assert.match(errors[0].message, /Missing metadata suffix/);
});

test('an open task without depends is an error; a done task without depends means none', () => {
  const open = parse(doc('- [ ] 1.1 X (verify: v; model: haiku)'));
  assert.match(open.errors[0].message, /Missing "depends:"/);
  const done = parse(doc('- [x] 1.1 X (verify: v; model: haiku)'));
  assert.equal(done.errors.length, 0);
  assert.deepEqual(done.tasks[0].depends, []);
});

test('a malformed checkbox line is reported', () => {
  const { errors } = parse(doc('- [] 1.1 oops'));
  assert.match(errors[0].message, /Malformed task line/);
  assert.equal(errors[0].line, 5);
});

test('a verify qualifier is accepted: "(verify, reworded ...: ...)"', () => {
  const { tasks, errors } = parse(doc('- [x] 1.1 X (verify, reworded by owner decision 2026-12-23: it passes; model: sonnet; depends: none)'));
  assert.equal(errors.length, 0);
  assert.equal(tasks[0].verify, 'it passes');
});

test('unknown dependency names file and line of the dependent', () => {
  const a = parse(doc(line('1.1', 'A', '9.9')));
  const { errors } = resolve(a.tasks, a.errors);
  assert.equal(errors.length, 1);
  assert.equal(formatError(errors[0]), 'f/tasks.md:5: Unknown dependency "9.9" of FND-101: no task 9.9 in bootstrap-foundation');
});

test('unknown prefix: a change with no prefix, and a dependency on an unknown change', () => {
  const none = parse(doc(line('1.1', 'A')), { change: 'add-mystery', prefix: null });
  assert.equal(none.errors[0].message.startsWith('Unknown prefix'), true);
  assert.equal(none.errors[0].line, 1);
  const a = parse(doc(line('1.1', 'A', 'add-mystery/1.1')));
  const r = resolve(a.tasks, a.errors, { 'bootstrap-foundation': 'FND' });
  assert.match(r.errors[0].message, /^Unknown prefix: dependency "add-mystery\/1\.1" of FND-101/);
});

test('duplicate number is an error naming both lines', () => {
  const { tasks, errors } = parse(doc(line('1.1', 'A'), line('1.1', 'B')));
  assert.equal(tasks.length, 1);
  assert.equal(formatError(errors[0]), 'f/tasks.md:6: Duplicate number 1.1 (first on line 5)');
});

test('a task outside its numbered section is reported', () => {
  const { errors } = parse('# Tasks\n\n## 1. One\n\n' + line('2.1', 'A') + '\n');
  assert.match(errors[0].message, /sits under section 1/);
});

test('cycles are reported, self-dependency included', () => {
  const t = parse(doc(line('1.1', 'A', '1.2'), line('1.2', 'B', '1.3'), line('1.3', 'C', '1.1'), line('1.4', 'D', '1.4')));
  const { errors } = resolve(t.tasks, t.errors);
  const msgs = errors.map((e) => e.message);
  assert.equal(msgs.length, 2);
  assert.ok(msgs.some((m) => m === 'Dependency cycle: FND-101 -> FND-102 -> FND-103 -> FND-101'));
  assert.ok(msgs.some((m) => m === 'Dependency cycle: FND-104 -> FND-104'));
  assert.equal(errors[0].file, 'f/tasks.md');
});

test('a task of every prefix gets its id; cross-change forms resolve', () => {
  const prefixes = loadPrefixes();
  // That every change has one is checked with the repository's real files below.
  assert.ok(Object.keys(prefixes).length > 0);
  for (const prefix of Object.keys(prefixes)) assert.match(prefix, /^[A-Z]{3}$/);
  assert.equal(new Set(Object.values(prefixes)).size, Object.keys(prefixes).length);
  const all = [];
  for (const [prefix, change] of Object.entries(prefixes)) {
    const deps = prefix === 'FND' ? 'none' : 'bootstrap-foundation/1.1';
    const r = parseTasksText(doc(line('1.1', `task of ${prefix}`, deps)), { file: `${change}/tasks.md`, change, prefix });
    assert.equal(r.errors.length, 0);
    assert.equal(r.tasks[0].id, `${prefix}-101`);
    all.push(...r.tasks);
  }
  const { errors } = resolve(all, [], Object.fromEntries(Object.entries(prefixes).map(([p, c]) => [c, p])));
  assert.deepEqual(errors, []);
  assert.deepEqual(all.find((t) => t.id === 'DBR-101').dependencies, ['FND-101']);
});

test('dependency forms: N.M, change/N.M, "change N.M", none, and a trailing note after a semicolon', () => {
  const a = parseTasksText(doc(line('1.1', 'A'), line('1.2', 'B', '1.1, add-library/1.1, add-librivox-debrid 1.1; owner decision 2026-12-22'), line('1.3', 'C', '1.2; done except the scenario "X", which task 1.9 covers')),
    { file: 'a/tasks.md', change: 'add-playback', prefix: 'PLY' });
  const b = parseTasksText(doc(line('1.1', 'L')), { file: 'b/tasks.md', change: 'add-library', prefix: 'LIB' });
  const c = parseTasksText(doc(line('1.1', 'D')), { file: 'c/tasks.md', change: 'add-librivox-debrid', prefix: 'DBR' });
  assert.deepEqual(a.errors, []);
  const r = resolve([...a.tasks, ...b.tasks, ...c.tasks], [], { 'add-playback': 'PLY', 'add-library': 'LIB', 'add-librivox-debrid': 'DBR' });
  assert.deepEqual(r.errors, []);
  const byId = Object.fromEntries(r.tasks.map((t) => [t.id, t]));
  assert.deepEqual(byId['PLY-102'].dependencies, ['PLY-101', 'LIB-101', 'DBR-101']);
  assert.equal(byId['PLY-102'].dependsNote, 'owner decision 2026-12-22');
  assert.deepEqual(byId['PLY-103'].dependencies, ['PLY-102']);
  assert.match(byId['PLY-103'].dependsNote, /^done except the scenario/);
  assert.deepEqual(byId['PLY-101'].dependencies, []);
});

test('a bad dependency token is reported', () => {
  const { errors } = parse(doc(line('1.1', 'A', 'soon')));
  assert.match(errors[0].message, /Bad dependency "soon" on task 1\.1/);
});

test('plain bullets and numberless headings (Workflow follow-up) are not tasks', () => {
  const { tasks, errors } = parse(doc(line('1.1', 'A')) + '\n## Workflow follow-up\n\n- Archive the change after review.\n- Needs add-library tasks 1.2.\n');
  assert.equal(tasks.length, 1);
  assert.deepEqual(errors, []);
});

test('--compare-board logic: ticks versus board state, both ways, plus missing on either side', () => {
  const { tasks } = parse(doc(line('1.1', 'A', 'none', 'x'), line('1.2', 'B', 'none', 'x'), line('1.3', 'C'), line('1.4', 'D'), line('1.5', 'E')));
  const board = [
    { id: 'FND-101', status: 'done' }, { id: 'FND-102', status: 'doing' }, { id: 'FND-103', status: 'done' },
    { id: 'FND-104', status: 'backlog' }, { id: 'FND-999', status: 'done' },
  ];
  const c = compareBoard(tasks, board);
  assert.deepEqual(c.ticked_not_done, [{ id: 'FND-102', status: 'doing' }]);
  assert.deepEqual(c.done_not_ticked, [{ id: 'FND-103', status: 'done' }]);
  assert.deepEqual(c.no_board_task, [{ id: 'FND-105', ticked: false }]);
  assert.deepEqual(c.no_tasks_line, [{ id: 'FND-999', status: 'done' }]);
  const out = formatComparison(c);
  assert.match(out, /ticked in tasks\.md but not done on the board: 1/);
  assert.match(out, /FND-102 \(board: doing\)/);
});

test('parseBoardFile reads ids and statuses and never writes the file', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'board-parse-'));
  const file = path.join(dir, 'x.board.md');
  const body = '---\nboardy: 1\n---\n\n# T\n\n## g\n\n### FND-101 One\nstatus: done\nagent: a\n\nLog:\n- status: not this\n\n### FND-102 Two; with semicolon\nstatus: backlog\n';
  fs.writeFileSync(file, body);
  const before = fs.statSync(file).mtimeMs;
  assert.deepEqual(parseBoardFile(file).map((b) => [b.id, b.status]), [['FND-101', 'done'], ['FND-102', 'backlog']]);
  assert.equal(fs.readFileSync(file, 'utf8'), body);
  assert.equal(fs.statSync(file).mtimeMs, before);
  fs.rmSync(dir, { recursive: true });
});

test('parseRepository skips archive and reads a fixture repository', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'board-repo-'));
  const base = path.join(dir, 'openspec', 'changes');
  for (const c of ['bootstrap-foundation', 'archive', 'add-library']) fs.mkdirSync(path.join(base, c), { recursive: true });
  fs.writeFileSync(path.join(base, 'bootstrap-foundation', 'tasks.md'), doc(line('1.1', 'A')));
  fs.writeFileSync(path.join(base, 'add-library', 'tasks.md'), doc(line('1.1', 'B', 'bootstrap-foundation/1.1')));
  fs.writeFileSync(path.join(base, 'archive', 'tasks.md'), doc('garbage'));
  const r = parseRepository(dir);
  assert.deepEqual(r.errors, []);
  assert.deepEqual(r.tasks.map((t) => t.id), ['LIB-101', 'FND-101'].sort((a, b) => (a === 'LIB-101' ? -1 : 1)));
  assert.equal(r.tasks.find((t) => t.id === 'LIB-101').file, path.join('openspec', 'changes', 'add-library', 'tasks.md'));
  fs.rmSync(dir, { recursive: true });
});

test('the repository real tasks.md files parse with no errors and one task per board id', () => {
  const { tasks, errors } = parseRepository(REPO_ROOT);
  assert.deepEqual(errors.map(formatError), []);
  const prefixes = loadPrefixes();
  // every prefix in prefixes.json is in use, and every change folder with a tasks.md has one
  assert.deepEqual([...new Set(tasks.map((t) => t.prefix))].sort(), Object.keys(prefixes).sort());
  assert.equal(new Set(tasks.map((t) => t.id)).size, tasks.length);
  assert.ok(tasks.length >= 800);
  // documented exceptions of the real files, each handled on purpose (tools/board/README.md):
  const byId = Object.fromEntries(tasks.map((t) => [t.id, t]));
  // "(verify, reworded by owner decision ...: ...)" is accepted; the qualifier is dropped
  assert.equal(byId['FND-304'].verify.startsWith('`make container-smoke`'), true);
  // done tasks without a "depends:" field mean no dependencies
  for (const id of ['REF-734', 'FND-717']) { assert.equal(byId[id].done, true); assert.deepEqual(byId[id].depends, []); }
  // a free-text note after ";" in the depends field is kept as a note and is not a dependency
  assert.match(byId['REF-117'].dependsNote, /^done except the scenario/);
  assert.deepEqual(byId['REF-117'].dependencies, ['REF-115', 'REF-116']);
  assert.equal(byId['SRD-335'].dependsNote, 'owner decision 2026-12-22');
  assert.deepEqual(tasks.filter((t) => t.dependsNote).map((t) => t.id).sort(), ['REF-117', 'SRD-335']);
  // the "<change> N.M" form, for the add-librivox-debrid tasks
  assert.deepEqual(byId['REF-735'].dependencies, ['DBR-703']);
  assert.deepEqual(byId['REF-736'].dependencies, ['REF-734', 'REF-735', 'DBR-705']);
  // ids follow the rule even where they look like exceptions
  assert.equal(byId['REF-730'].number, 30);
  assert.equal(byId['FND-715'].group, 7);
});

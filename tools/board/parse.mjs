// Parser for openspec/changes/*/tasks.md (bootstrap-foundation 6.2, FND-602).
// Dependency-free Node. Reads every active change's tasks.md into task objects
// { id, change, prefix, section, group, number, done, text, verify, model, depends, dependsNote,
//   dependencies (task ids), file, line } and resolves dependencies inside a change and across changes.
// It never writes a file. The sync (FND-603) builds on this module.
//
// Format as found (see tools/board/README.md for the full account):
//   ## <group>. <section title>                       a task section; other `## ` headings (Workflow follow-up) hold no tasks
//   - [ ] <group>.<n> <text> (verify: <v>; model: <haiku|sonnet|opus>; depends: <list>)
// Board id = <PREFIX>-<group><two-digit n>, e.g. 2.3 of bootstrap-foundation = FND-203.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = path.resolve(HERE, '..', '..');
export const MODELS = ['haiku', 'sonnet', 'opus'];

const TASK_LINE = /^- \[( |x|X)\] (\d+)\.(\d+) (.*)$/;
const ANY_CHECKBOX = /^\s*- \[[^\]]?\]/;
const SECTION = /^## (\d+)\. (.*?)\s*$/;
// verify may contain ';', backticks and nested parentheses: the suffix is anchored at the end of the line
// and `; model:` is the last such separator. `(verify, <qualifier>: ...)` is accepted (task 3.4 of bootstrap-foundation). `; depends:` is optional only on done tasks (see below).
const SUFFIX = /\(verify(?:, [^:]*)?: (.*); model: (haiku|sonnet|opus)(?:; depends: (.*?))?\)\s*$/;

export function loadPrefixes(file = path.join(HERE, 'prefixes.json')) {
  return JSON.parse(fs.readFileSync(file, 'utf8')); // { PREFIX: change }
}

export function boardId(prefix, group, n) {
  return `${prefix}-${Number(group)}${String(Number(n)).padStart(2, '0')}`;
}

/** Parse one tasks.md. `ctx.prefix` is the change's prefix or null (then an "Unknown prefix" error is raised). */
export function parseTasksText(text, { file, change, prefix }) {
  const tasks = [];
  const errors = [];
  const err = (line, message) => errors.push({ file, line, message });
  if (!prefix) err(1, `Unknown prefix: change "${change}" has no entry in prefixes.json`);
  let section = null; // { group, title } of the current numbered section, or null
  const seen = new Map(); // "g.n" -> line
  const lines = text.split(/\r?\n/);
  lines.forEach((raw, idx) => {
    const line = idx + 1;
    const h = SECTION.exec(raw);
    if (h) { section = { group: Number(h[1]), title: h[2] }; return; }
    if (/^## /.test(raw)) { section = null; return; } // e.g. "Workflow follow-up": notes, not tasks
    const m = TASK_LINE.exec(raw);
    if (!m) {
      if (ANY_CHECKBOX.test(raw)) err(line, `Malformed task line (expected "- [ ] <group>.<n> <text> (verify: ...; model: ...; depends: ...)"): ${raw.slice(0, 80)}`);
      return; // plain bullets, prose and blank lines are not tasks
    }
    const done = m[1] !== ' ';
    const group = Number(m[2]);
    const number = Number(m[3]);
    const key = `${group}.${number}`;
    const s = SUFFIX.exec(m[4]);
    if (!s) { err(line, `Missing metadata suffix on task ${key}: expected "(verify: ...; model: haiku|sonnet|opus; depends: ...)"`); return; }
    if (s[3] === undefined && !done) { err(line, `Missing "depends:" in the metadata suffix of open task ${key} (write "depends: none")`); return; }
    if (seen.has(key)) { err(line, `Duplicate number ${key} (first on line ${seen.get(key)})`); return; }
    seen.set(key, line);
    if (!section) err(line, `Task ${key} is not under a numbered "## <group>. <title>" section`);
    else if (section.group !== group) err(line, `Task ${key} sits under section ${section.group} ("${section.title}")`);
    // depends: a comma list; a ';' ends the list and starts a free-text note (ignored, kept as dependsNote)
    let depsRaw = s[3] === undefined ? 'none' : s[3];
    let note = null;
    const semi = depsRaw.indexOf(';');
    if (semi >= 0) { note = depsRaw.slice(semi + 1).trim(); depsRaw = depsRaw.slice(0, semi); }
    depsRaw = depsRaw.trim();
    const depends = [];
    if (depsRaw !== 'none' && depsRaw !== '') {
      for (const tok of depsRaw.split(',').map((t) => t.trim())) {
        const d = /^(?:([a-z][a-z0-9-]*)[/ ])?(\d+)\.(\d+)$/.exec(tok);
        if (!d) { err(line, `Bad dependency "${tok}" on task ${key}: expected N.M, <change>/N.M or "<change> N.M"`); continue; }
        depends.push({ change: d[1] || change, group: Number(d[2]), number: Number(d[3]), raw: tok });
      }
    }
    tasks.push({
      id: prefix ? boardId(prefix, group, number) : null,
      change, prefix, section: section ? section.title : null, group, number, done,
      text: m[4].slice(0, s.index).trim(), verify: s[1].trim(), model: s[2],
      depends, dependsNote: note, dependencies: [], file, line,
    });
  });
  return { tasks, errors };
}

/** Parse every change under `<repo>/openspec/changes` (not `archive`) and resolve dependencies. */
export function parseRepository(repoRoot = REPO_ROOT, prefixes = loadPrefixes()) {
  const base = path.join(repoRoot, 'openspec', 'changes');
  const byChange = Object.fromEntries(Object.entries(prefixes).map(([p, c]) => [c, p]));
  const tasks = [];
  const errors = [];
  for (const change of fs.readdirSync(base).sort()) {
    if (change === 'archive') continue;
    const file = path.join(base, change, 'tasks.md');
    if (!fs.existsSync(file)) continue;
    const r = parseTasksText(fs.readFileSync(file, 'utf8'), { file: path.relative(repoRoot, file), change, prefix: byChange[change] || null });
    tasks.push(...r.tasks);
    errors.push(...r.errors);
  }
  return resolve(tasks, errors, byChange);
}

/** Resolve dependencies across the given tasks; returns { tasks, errors }. */
export function resolve(tasks, errors = [], byChange = null) {
  const out = [...errors];
  const byKey = new Map();
  const byId = new Map();
  for (const t of tasks) {
    byKey.set(`${t.change}/${t.group}.${t.number}`, t);
    if (t.id) {
      if (byId.has(t.id)) out.push({ file: t.file, line: t.line, message: `Duplicate board id ${t.id} (also ${byId.get(t.id).file}:${byId.get(t.id).line})` });
      else byId.set(t.id, t);
    }
  }
  const knownChanges = new Set(tasks.map((t) => t.change));
  for (const t of tasks) {
    for (const d of t.depends) {
      const target = byKey.get(`${d.change}/${d.group}.${d.number}`);
      if (target) { t.dependencies.push(target.id); continue; }
      const prefixKnown = byChange ? d.change in byChange : knownChanges.has(d.change);
      out.push({
        file: t.file, line: t.line,
        message: prefixKnown
          ? `Unknown dependency "${d.raw}" of ${t.id || `${t.change} ${t.group}.${t.number}`}: no task ${d.group}.${d.number} in ${d.change}`
          : `Unknown prefix: dependency "${d.raw}" of ${t.id || `${t.change} ${t.group}.${t.number}`} names change "${d.change}", which is not in prefixes.json`,
      });
    }
  }
  // cycles (depth-first, colours); each cycle is reported once at the task where it was found
  const idMap = new Map(tasks.filter((t) => t.id).map((t) => [t.id, t]));
  const state = new Map();
  const stack = [];
  const visit = (t) => {
    state.set(t.id, 1); stack.push(t.id);
    for (const id of t.dependencies) {
      const u = idMap.get(id);
      if (!u) continue;
      if (state.get(id) === 1) {
        const cyc = [...stack.slice(stack.indexOf(id)), id];
        out.push({ file: t.file, line: t.line, message: `Dependency cycle: ${cyc.join(' -> ')}` });
      } else if (!state.has(id)) visit(u);
    }
    stack.pop(); state.set(t.id, 2);
  };
  for (const t of tasks) if (t.id && !state.has(t.id)) visit(t);
  return { tasks, errors: out };
}

export function formatError(e) { return `${e.file}:${e.line}: ${e.message}`; }

// ---- board comparison (read-only) -------------------------------------------------------------

/** Parse a boardy board file into [{ id, status, title }] (reads the file, never writes it). */
export function parseBoardFile(file) {
  const out = [];
  let cur = null;
  for (const raw of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const h = /^### (\S+) (.*)$/.exec(raw);
    if (h) { cur = { id: h[1], title: h[2], status: null }; out.push(cur); continue; }
    if (cur && cur.status === null) {
      const s = /^status: (\S+)/.exec(raw);
      if (s) cur.status = s[1];
    }
  }
  return out;
}

/** Where the done ticks and the board's done state disagree, both ways. */
export function compareBoard(tasks, boardTasks) {
  const board = new Map(boardTasks.map((b) => [b.id, b]));
  const ids = new Set(tasks.map((t) => t.id));
  const ticked_not_done = [];
  const done_not_ticked = [];
  const no_board_task = [];
  for (const t of tasks) {
    const b = board.get(t.id);
    if (!b) { no_board_task.push({ id: t.id, ticked: t.done }); continue; }
    const boardDone = b.status === 'done';
    if (t.done && !boardDone) ticked_not_done.push({ id: t.id, status: b.status });
    if (!t.done && boardDone) done_not_ticked.push({ id: t.id, status: b.status });
  }
  const no_tasks_line = boardTasks.filter((b) => !ids.has(b.id)).map((b) => ({ id: b.id, status: b.status }));
  return { ticked_not_done, done_not_ticked, no_board_task, no_tasks_line, tasks: tasks.length, board: boardTasks.length };
}

export function formatComparison(c) {
  const L = [];
  L.push(`tasks.md tasks: ${c.tasks}, board tasks: ${c.board}`);
  L.push(`ticked in tasks.md but not done on the board: ${c.ticked_not_done.length}`);
  L.push(`done on the board but not ticked in tasks.md: ${c.done_not_ticked.length}`);
  L.push(`tasks.md task with no board task: ${c.no_board_task.length}`);
  L.push(`board task with no tasks.md line: ${c.no_tasks_line.length}`);
  const sec = (title, rows, f) => { if (rows.length) { L.push('', `${title}:`); for (const r of rows) L.push(`  ${f(r)}`); } };
  sec('ticked, board not done', c.ticked_not_done, (r) => `${r.id} (board: ${r.status})`);
  sec('board done, not ticked', c.done_not_ticked, (r) => `${r.id}`);
  sec('no board task', c.no_board_task, (r) => `${r.id} (${r.ticked ? 'ticked' : 'open'})`);
  sec('no tasks.md line', c.no_tasks_line, (r) => `${r.id} (board: ${r.status})`);
  return L.join('\n');
}

// ---- command line -----------------------------------------------------------------------------

function main(argv) {
  const args = argv.slice(2);
  const opt = (name) => { const i = args.indexOf(name); return i >= 0 ? args[i + 1] : null; };
  const { tasks, errors } = parseRepository();
  for (const e of errors) console.error(formatError(e));
  if (args.includes('--compare-board')) {
    const file = opt('--board') || process.env.BOARDY_FILE || path.join(REPO_ROOT, 'golpo.board.md');
    console.log(formatComparison(compareBoard(tasks, parseBoardFile(file))));
    return errors.length ? 1 : 0;
  }
  if (args.includes('--json')) console.log(JSON.stringify(tasks, null, 2));
  else console.log(`${tasks.length} tasks in ${new Set(tasks.map((t) => t.change)).size} changes, ${errors.length} errors`);
  return errors.length ? 1 : 0;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) process.exitCode = main(process.argv);

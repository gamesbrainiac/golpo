import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import assert from 'node:assert/strict';
import { Before, After, Given, When, Then } from '@cucumber/cucumber';

// Steps of the agent-workflow scenarios (FND-601).
//
// The real scenarios drive the installed `boardy` CLI against a FIXTURE board in a temporary
// folder. Every call passes --file and --agent explicitly and clears BOARDY_FILE / BOARDY_AGENT,
// so the repository's own golpo.board.md can never be read or written from here.
//
// The other scenarios are deferred with @wip @<task id>; their steps below are stubs that fail if
// executed. (Board sync, orchestrator and Jev helper were dropped by the owner on 2026-12-27.)

const BOARD_HEAD = `---
boardy: 1
title: Fixture
columns:
  - { id: backlog, kind: backlog }
  - { id: ready, kind: ready }
  - { id: doing, kind: active }
  - { id: review, kind: review }
  - { id: done, kind: done }
  - { id: cancelled, kind: cancelled }
---
`;

const boardyEnv = () => {
  const env = { ...process.env };
  delete env.BOARDY_FILE;
  delete env.BOARDY_AGENT;
  return env;
};

const taskBlock = (id, title, extra = '') =>
  `\n### ${id} ${title}\nstatus: ready\n\n${extra}\n`;

Before({ tags: '@boardy' }, function () {
  const probe = spawnSync('boardy', ['--version'], { encoding: 'utf8', env: boardyEnv() });
  if (probe.error || probe.status !== 0) {
    process.stderr.write('agent-workflow: skipped, boardy is not installed (npm install -g the pinned boardy)\n');
    return 'skipped';
  }
  return undefined;
});

After({ tags: '@boardy' }, function () {
  if (this.boardDir) {
    spawnSync('rm', ['-rf', this.boardDir]);
    this.boardDir = null;
  }
});

/** Create the fixture board folder and file; `tasks` is the Markdown body after the header. */
function makeBoard(world, body) {
  world.boardDir = mkdtempSync(join(tmpdir(), 'golpo-board-'));
  world.boardFile = join(world.boardDir, 'fixture.board.md');
  writeFileSync(world.boardFile, BOARD_HEAD + body);
}

const boardyArgs = (world, agent, args) => ['--file', world.boardFile, '--agent', agent, ...args];

function boardy(world, agent, args) {
  const r = spawnSync('boardy', boardyArgs(world, agent, args), { encoding: 'utf8', env: boardyEnv() });
  return { code: r.status ?? -1, out: (r.stdout ?? '') + (r.stderr ?? '') };
}

function boardyAsync(world, agent, args) {
  return new Promise((resolve) => {
    const child = spawn('boardy', boardyArgs(world, agent, args), { env: boardyEnv() });
    let out = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (out += d));
    child.on('close', (code) => resolve({ code: code ?? -1, out }));
  });
}

/** The `boardy show` text of one task (list filters by the acting agent, show does not). */
const stateOf = (world, id) => {
  const r = boardy(world, 'lead', ['show', id]);
  assert.equal(r.code, 0, r.out);
  return r.out;
};

const registerAgents = (world, ...ids) => {
  for (const id of ids) {
    const r = boardy(world, 'lead', ['agent', 'add', id, '--model', 'sonnet', '--role', 'builder']);
    assert.equal(r.code, 0, r.out);
  }
};

// Two agents race
Given('a fixture board with two ready tasks and two registered agents', function () {
  makeBoard(this, taskBlock('FX-1', 'First') + taskBlock('FX-2', 'Second'));
  registerAgents(this, 'agent-a', 'agent-b');
});
When('two agents try to claim the same task', async function () {
  this.claims = await Promise.all([
    boardyAsync(this, 'agent-a', ['claim', 'FX-1']),
    boardyAsync(this, 'agent-b', ['claim', 'FX-1']),
  ]);
});
Then('exactly one succeeds', function () {
  const wins = this.claims.filter((c) => c.code === 0);
  assert.equal(wins.length, 1, JSON.stringify(this.claims));
  assert.notEqual(this.claims.find((c) => c.code !== 0).code, 0);
  this.loser = this.claims[0].code === 0 ? 'agent-b' : 'agent-a';
  this.winner = this.claims[0].code === 0 ? 'agent-a' : 'agent-b';
});
Then('the other picks a different task', function () {
  const next = boardy(this, this.loser, ['claim', 'FX-2']);
  assert.equal(next.code, 0, next.out);
  assert.match(stateOf(this, 'FX-1'), new RegExp(`state: claimed\\nstatus: doing\\nagent: ${this.winner}\\n`));
  assert.match(stateOf(this, 'FX-2'), new RegExp(`state: claimed\\nstatus: doing\\nagent: ${this.loser}\\n`));
});

// Agent goes quiet
Given('an agent has claimed a task on a fixture board', function () {
  makeBoard(this, taskBlock('FX-1', 'Only task'));
  registerAgents(this, 'agent-a', 'agent-b');
  const r = boardy(this, 'agent-a', ['claim', 'FX-1']);
  assert.equal(r.code, 0, r.out);
});
When("an agent's lease expires without completion", function () {
  // The fixture is ours: move its lease into the past instead of waiting 30 minutes.
  const text = readFileSync(this.boardFile, 'utf8');
  assert.match(text, /^lease: .+$/m);
  writeFileSync(this.boardFile, text.replace(/^lease: .+$/m, 'lease: 2020-01-01T00:00:00Z'));
});
Then('the task shows as stale', function () {
  assert.match(stateOf(this, 'FX-1'), /state: stale/);
});
Then('the task can be reclaimed by another agent', function () {
  const r = boardy(this, 'agent-b', ['claim', 'FX-1']);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /claimed by agent-b/);
});

// Completion with unmet acceptance
Given('an agent has claimed a task that has an unticked acceptance item', function () {
  makeBoard(this, taskBlock('FX-1', 'Needs acceptance', 'Acceptance:\n- [ ] the first item is shown\n'));
  registerAgents(this, 'agent-a');
  const r = boardy(this, 'agent-a', ['claim', 'FX-1']);
  assert.equal(r.code, 0, r.out);
});
When('an agent tries to complete a task with an unticked acceptance item', function () {
  this.completion = boardy(this, 'agent-a', ['done', 'FX-1']);
});
Then('completion is refused', function () {
  assert.notEqual(this.completion.code, 0, this.completion.out);
  assert.match(this.completion.out, /unticked acceptance item/);
  assert.match(stateOf(this, 'FX-1'), /status: doing/);
});

// Deferred scenarios: each stub fails if executed. The implementing task makes them real.
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const stub = (define, task, text) =>
  define(new RegExp(`^${esc(text)}$`), function () {
    throw new Error(`pending (${task}): ${text}`);
  });

// FND-605 (the agent guide)
stub(When, 'FND-605', 'the orchestrator starts an agent for task LIB-104');
stub(Then, 'FND-605', "the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content");
stub(When, 'FND-605', '`make check` fails at the end of a task');
stub(Then, 'FND-605', 'the agent does not complete the task and logs the failing gate');
stub(When, 'FND-605', 'an agent finishes a task tagged security');
stub(Then, 'FND-605', 'the task moves to review and is completed only after a reviewer agent on the opus tier or a human approves');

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
// The other scenarios (sync, orchestrator, Jev helper) are deferred with @wip @<task id>; their
// steps below are stubs that fail if executed. The Jev ones will run against a stub endpoint on
// localhost: no step may contact the real service or read an API key.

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

// Deferred scenarios: each stub fails if executed. The implementing task (in the comment) makes
// them real; the Jev ones against a stub endpoint on localhost only.
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const stub = (define, task, text) =>
  define(new RegExp(`^${esc(text)}$`), function () {
    throw new Error(`pending (${task}): ${text}`);
  });

// FND-603 (sync) and FND-604 (write-back, readiness)
stub(When, 'FND-603', 'the sync runs for a change with 12 tasks and an empty board');
stub(Then, 'FND-603', 'the board contains 12 tasks whose ids, titles, dependencies and acceptance items match `tasks.md`');
stub(Then, 'FND-603', '`boardy validate` reports no errors');
stub(When, 'FND-603', 'the sync runs again after two tasks were completed on the board');
stub(Then, 'FND-603', 'no task is duplicated and the two tasks remain done');
stub(When, 'FND-603', 'a task is appended to `tasks.md` and the sync runs');
stub(Then, 'FND-603', 'exactly one new board task is created');
stub(When, 'FND-603', 'a task names a dependency that does not exist in any change');
stub(Then, 'FND-603', 'the sync fails and names the task and the unknown dependency');
stub(When, 'FND-604', 'board task FND-203 is done and the sync runs');
stub(Then, 'FND-604', 'task 2.3 in `bootstrap-foundation/tasks.md` is checked');
stub(When, 'FND-604', 'the last dependency of a backlog task is completed and the sync runs');
stub(Then, 'FND-604', 'that task is in the ready column');
// FND-605 (brief), FND-607 and FND-608 (orchestrator)
stub(When, 'FND-605', 'the orchestrator starts an agent for task LIB-104');
stub(Then, 'FND-605', "the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content");
stub(When, 'FND-607', 'the orchestrator starts a task tagged `model:haiku`');
stub(Then, 'FND-607', 'the agent runs on the haiku tier and is registered on the board with that model');
stub(When, 'FND-607', 'an agent finishes a task having used 48,000 tokens');
stub(Then, 'FND-607', "the board's agent roster shows that usage added to the agent's total");
stub(When, 'FND-608', 'a haiku task fails `make check` on two attempts');
stub(Then, 'FND-608', 'it is released and restarted on sonnet, with a log entry stating the escalation and reason');
stub(When, 'FND-608', '`make check` fails at the end of a task');
stub(Then, 'FND-608', 'the agent does not complete the task and logs the failing gate');
stub(When, 'FND-608', 'an agent finishes a task tagged security');
stub(Then, 'FND-608', 'the task moves to review and is completed only after a reviewer agent on the opus tier or a human approves');
// FND-609, FND-610, FND-611 (Jev helper, against a stub endpoint on localhost)
stub(When, 'FND-610', 'a check fails with a 2,000 line log and the agent asks the helper which lines explain the failure');
stub(Then, 'FND-610', 'the helper returns the ranked relevant lines and the failure class with probabilities, and the agent reads only those lines');
stub(When, 'FND-610', "Jev's probability for a yes/no judgment falls between 0.3 and 0.7");
stub(Then, 'FND-610', 'the helper reports the judgment as unsettled and the agent falls back to reading the source material itself');
stub(When, 'FND-609', 'the API key is missing or the call fails');
stub(Then, 'FND-609', 'the helper exits with a distinct error code and the agent proceeds without it, logging that it did');
stub(When, 'FND-611', 'the helper is given input containing a detected secret');
stub(Then, 'FND-611', 'it refuses to send the request and reports the reason');

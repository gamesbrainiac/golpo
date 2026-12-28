import { spawn, spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import assert from 'node:assert/strict';
import { Before, After, Given, When, Then } from '@cucumber/cucumber';

// Steps of the agent-workflow scenarios (FND-601).
//
// The real scenarios drive the installed `boardy` CLI against a FIXTURE board in a temporary
// folder. Every call passes --file and --agent explicitly and clears BOARDY_FILE / BOARDY_AGENT,
// so the repository's own golpo.board.md can never be read or written from here.
//
// The guide scenarios (FND-605) read AGENTS.md. (Board sync, orchestrator and Jev helper were dropped by the
// owner on 2026-12-27.)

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

// FND-605 (the agent guide): the steps read AGENTS.md and the real Makefile of this repository, and render
// the brief template of the guide for a sample task. Nothing here runs a gate.
const repoRoot = join(dirname(fileURLToPath(import.meta.url)), '../../..');
const guide = () => readFileSync(join(repoRoot, 'AGENTS.md'), 'utf8');
/** The text of one bold-led bullet of the guide ("- **Gates fail.** ..."), continuation lines included. */
const guideItem = (name) => {
  const m = guide().match(new RegExp(`^- \\*\\*${name}\\.\\*\\*[\\s\\S]*?(?=\\n- \\*\\*|\\n\\n)`, 'm'));
  assert.ok(m, `AGENTS.md has no item "${name}"`);
  return m[0].replace(/\s+/g, ' ');
};
const makeTargets = () =>
  new Set([...readFileSync(join(repoRoot, 'Makefile'), 'utf8').matchAll(/^([a-z][a-z0-9-]*):/gm)].map((m) => m[1]));

When('the final `make check` fails in a file the agent touched', function () {
  this.item = guideItem('Gates fail');
});
Then('the agent does not complete the task and logs the failing gate', function () {
  assert.match(this.item, /final `make check` fails in a file you touched/);
  assert.match(this.item, /the task is not done/);
  assert.match(this.item, /log the failing gate/);
  assert.ok(makeTargets().has('check'));
});

When('the final `make check` fails in a test in a file the agent did not touch', function () {
  this.item = guideItem('Failure outside the touched files');
});
Then(
  'the agent reruns that test file alone and, when it passes, counts the gate as green and reports both results',
  function () {
    assert.match(this.item, /fails in a test in a file you did not touch/);
    assert.match(this.item, /rerun that test file alone/);
    assert.match(this.item, /passes alone the gate counts as green; report both results/);
  },
);

When(/^a change touches only README\.md and Markdown under `docs\/`$/, function () {
  this.item = guideItem('Documentation-only change');
});
Then('the agent runs `make check-docs` in place of `make check`', function () {
  assert.match(this.item, /only `README.md` and Markdown under `docs\/`/);
  assert.match(this.item, /run\s+`make check-docs` in place of `make check`/);
  assert.ok(makeTargets().has('check-docs'), 'the Makefile has no check-docs target');
  assert.ok(readFileSync(join(repoRoot, 'tools/check-docs/check-docs.mjs'), 'utf8').includes('REFUSES'));
});

When('an agent finishes a task tagged security', function () {
  this.item = guideItem('Security-critical task');
});
Then(
  'the task moves to review and is completed only after a reviewer agent on the opus tier or a human approves',
  function () {
    assert.match(this.item, /tagged security/);
    assert.match(this.item, /goes to review and not to done/);
    assert.match(this.item, /only after a reviewer agent on the opus tier or a human approves/);
  },
);

// Briefing an agent: render the guide's own template (between its markers) for task LIB-104.
const TEMPLATE = /<!-- brief-template:start -->\n```text\n([\s\S]*?)```\n<!-- brief-template:end -->/;
When('the orchestrator starts an agent for task LIB-104', function () {
  const m = guide().match(TEMPLATE);
  assert.ok(m, 'AGENTS.md has no brief template between its markers');
  const fields = {
    TASK_ID: 'LIB-104',
    MODEL_TIER: 'sonnet',
    BOARD_FILE: 'golpo.board.md',
    AGENT_ID: 'lib-104',
    GUIDE_PATH: 'AGENTS.md',
  };
  this.brief = m[1].replace(/\{\{([A-Z_]+)\}\}/g, (_, k) => {
    assert.ok(k in fields, `the template has an unknown field ${k}`);
    return fields[k];
  });
  assert.doesNotMatch(this.brief, /\{\{/);
});
Then(
  "the brief contains the task id, the board file, the model tier and the guide path, and no copy of the guide's content",
  function () {
    for (const needle of ['LIB-104', 'golpo.board.md', 'sonnet', 'AGENTS.md']) {
      assert.ok(this.brief.includes(needle), `the brief lacks ${needle}:\n${this.brief}`);
    }
    assert.ok(this.brief.split(/\s+/).length <= 40, 'a brief is a few lines');
    // No line of the guide outside the template may appear in the brief.
    const rest = guide().replace(TEMPLATE, '');
    for (const line of this.brief.split('\n').map((l) => l.trim()).filter((l) => l.length > 20)) {
      assert.ok(!rest.includes(line), `the brief copies the guide: ${line}`);
    }
  },
);

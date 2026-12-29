#!/usr/bin/env node
// A pretend adb with one pretend phone in FAKE_STATE (a folder). Records every call, one JSON array a line.
// FAKE (JSON): { devices, installFails, changesDuringRun, results: { <journey>: pass|fail|crash|hang }, sdk,
// asks: { <journey>: [<fault>, …] }, answerFails, props: { <property>: value }, settings: { <setting>: value }, storeAddress }
import { appendFileSync, existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const state = process.env.FAKE_STATE;
const fake = JSON.parse(process.env.FAKE ?? '{}');
const at = (name) => join(state, name);
const args = process.argv.slice(2);
appendFileSync(at('calls'), `${JSON.stringify(args)}\n`);
const call = args[0] === '-s' ? args.slice(2) : args;
const TEST = 'me.nafiulis.golpo.e2e';
const end = (text, status = 0) => {
  process.stdout.write(text);
  process.exit(status);
};
const pkg = (id, updated) =>
  `Packages:\n  Package [${id}] (abc123):\n    versionCode=7 minSdk=26 targetSdk=36\n    versionName=1.2.3\n    lastUpdateTime=${updated}\n    User 0: ceDataInode=1 installed=true\n      firstInstallTime=2026-01-01 10:00:00\n\nQueries:\n`;

if (call[0] === 'devices') end(`List of devices attached\n${fake.devices ?? 'SERIAL-ONE\tdevice\n'}\n`);
if (call[0] === 'install') {
  if (fake.installFails) end(`adb: failed to install on SERIAL-ONE: Failure [INSTALL_FAILED_USER_RESTRICTED]\n`, 1);
  if (fake.installHangs) {
    writeFileSync(at('installed'), '');
    writeFileSync(at('hanging'), '');
    setTimeout(() => {}, 60_000);
  } else {
    writeFileSync(at('installed'), '');
    end('Success\n');
  }
} else if (call[0] === 'uninstall') {
  if (!existsSync(at('installed'))) end('Failure [DELETE_FAILED_INTERNAL_ERROR]\n', 1);
  rmSync(at('installed'));
  end('Success\n');
} else if (call[0] === 'logcat') {
  end('12-26 10:00:00 I flutter : hello\n');
} else if (call[0] === 'shell') {
  const line = call[1];
  const journey = existsSync(at('journey')) ? readFileSync(at('journey'), 'utf8') : '';
  const wanted = fake.results?.[journey] ?? 'pass';
  let m;
  if (line === 'getprop ro.build.version.sdk') end(`${fake.sdk ?? 36}\n`);
  if ((m = /^getprop (\S+)$/.exec(line))) end(`${fake.props?.[m[1]] ?? ''}\n`);
  if ((m = /^settings get global (\S+)$/.exec(line))) end(`${fake.settings?.[m[1]] ?? 'null'}\n`);
  // No echo comes back from the store's computer; the name is looked up all the same.
  if ((m = /^ping .* (\S+)$/.exec(line))) end(fake.storeAddress ? `PING ${m[1]} (${fake.storeAddress}) 56(84) bytes of data.\n` : `ping: unknown host ${m[1]}\n`, fake.storeAddress ? 1 : 2);
  if ((m = /^dumpsys package (\S+)$/.exec(line))) {
    const id = m[1];
    if (id === TEST) end(existsSync(at('installed')) ? pkg(id, '2026-12-26 10:00:00') : `Unable to find package: ${id}\n`);
    if (id === 'me.nafiulis.golpo.open') end(`Unable to find package: ${id}\n`);
    end(pkg(id, fake.changesDuringRun && journey ? '2026-12-26 11:11:11' : '2026-12-01 09:00:00'));
  }
  if ((m = /echo (\d+) (ok|failed) > files\/e2e\/fault-answer/.exec(line))) {
    if (fake.answerFails) end('no such process\n', 1);
    appendFileSync(at('answers'), `${journey} ${m[1]} ${m[2]}\n`);
    end('');
  }
  if ((m = /echo (\S+) > /.exec(line))) {
    writeFileSync(at('journey'), m[1]);
    end('');
  }
  if (line.startsWith('am start')) {
    if (wanted === 'hang') writeFileSync(at('hanging'), '');
    end('Status: ok\n');
  }
  if (line.startsWith('pidof')) end(wanted === 'crash' ? '' : '4242\n', wanted === 'crash' ? 1 : 0);
  if ((m = /cat files\/e2e\/(\S+)$/.exec(line))) {
    // A journey asks for its faults one after the other, and ends when the last one was answered.
    const asks = fake.asks?.[journey] ?? [];
    const answers = existsSync(at('answers')) ? readFileSync(at('answers'), 'utf8').split('\n').filter((l) => l.startsWith(`${journey} `)).length : 0;
    if (m[1].endsWith('-ask.json')) {
      const n = Math.min(answers + 1, asks.length);
      end(n === 0 ? 'cat: No such file\n' : JSON.stringify({ n, fault: asks[n - 1] }), n === 0 ? 1 : 0);
    }
    if (m[1].endsWith('.json') && answers < asks.length) end('cat: No such file\n', 1);
    if (m[1].endsWith('.json')) {
      if (wanted === 'crash' || wanted === 'hang') end('cat: No such file\n', 1);
      end(JSON.stringify({ passed: wanted === 'pass', summary: wanted === 'pass' ? 'All tests passed!' : 'Some tests failed.', pictures: [`${journey}-end.png`, '../../databases/x.png'] }));
    }
    end(m[1].endsWith('.png') ? 'PNG' : 'log\n');
  }
  end('');
} else {
  end(`unexpected: ${args.join(' ')}\n`, 9);
}

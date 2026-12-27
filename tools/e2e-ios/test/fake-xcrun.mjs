#!/usr/bin/env node
// A pretend `xcrun simctl` whose simulators are the file `devices.json` in FAKE_STATE. Records every call, one JSON
// array a line. FAKE (JSON): { xcode: 'none'|'licence', runtimes, createFails, createSilent, bootHangs, bootFails,
// installFails, stubborn, results: { <journey>: pass|fail|crash|hang }, reports: { <journey>: [line] } }
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const state = process.env.FAKE_STATE;
const fake = JSON.parse(process.env.FAKE ?? '{}');
const at = (name) => join(state, name);
const [tool, verb, udid, ...rest] = process.argv.slice(2);
appendFileSync(at('calls'), `${JSON.stringify(process.argv.slice(2))}\n`);
const end = (text = '', status = 0) => {
  (status === 0 ? process.stdout : process.stderr).write(text);
  process.exit(status);
};
if (tool !== 'simctl') end('unexpected tool\n', 9);
if (fake.xcode === 'none') end('xcrun: error: unable to find utility "simctl", not a developer tool or in PATH\n', 72);
if (fake.xcode === 'licence') end('You have not agreed to the Xcode license agreements.\n', 69);

const devices = JSON.parse(readFileSync(at('devices.json'), 'utf8'));
const save = () => writeFileSync(at('devices.json'), JSON.stringify(devices));
const all = Object.values(devices).flat();
const device = all.find((d) => d.udid === udid);
const data = join(state, 'sim', udid ?? 'x', 'data');
const hang = () => {
  writeFileSync(at('hanging'), '');
  setTimeout(() => {}, 60_000);
};

if (verb === 'list') end(JSON.stringify(rest[0] === 'runtimes' ? { runtimes: fake.runtimes ?? JSON.parse(readFileSync(at('runtimes.json'), 'utf8')) } : { devices }));
else if (verb === 'create') {
  if (fake.createFails) end('Invalid device type\n', 1);
  const made = '00000000-1111-2222-3333-444444444444';
  (devices[rest[1]] ??= []).push({ udid: made, name: udid, state: 'Shutdown' });
  save();
  if (fake.createSilent) end('CoreSimulatorService connection became invalid\n', 1);
  end(`${made}\n`);
} else if (!device) end(`Invalid device: ${udid}\n`, 148);
else if (verb === 'boot') {
  if (fake.bootFails) end('Unable to boot device\n', 1);
  device.state = 'Booted';
  save();
  end();
} else if (verb === 'bootstatus') {
  if (fake.bootHangs) hang();
  else end('Finished\n');
} else if (verb === 'install') {
  if (fake.installFails) end('An error was encountered (domain=IXErrorDomain)\n', 1);
  mkdirSync(data, { recursive: true });
  end();
} else if (verb === 'get_app_container') end(`${data}\n`);
else if (verb === 'terminate') end('found nothing to terminate\n', 3);
else if (verb === 'launch') {
  const folder = join(data, 'Documents/e2e');
  const journey = readFileSync(join(folder, 'journey'), 'utf8');
  if (!existsSync(join(folder, 'fixtures.json'))) end('no fixtures\n', 9);
  writeFileSync(at('fixtures'), Object.keys(JSON.parse(readFileSync(join(folder, 'fixtures.json'), 'utf8'))).join('\n'));
  const wanted = fake.results?.[journey] ?? 'pass';
  if (wanted === 'hang') writeFileSync(at('hanging'), '');
  if (wanted === 'pass' || wanted === 'fail') {
    writeFileSync(join(folder, `${journey}.log`), 'log\n');
    writeFileSync(join(folder, `${journey}-end.png`), 'PNG');
    writeFileSync(
      join(folder, `${journey}.json`),
      JSON.stringify({ passed: wanted === 'pass', summary: wanted === 'pass' ? 'All tests passed!' : 'Some tests failed.', pictures: [`${journey}-end.png`, '../../x.png'], report: fake.reports?.[journey] }),
    );
  }
  // The command under test is alive; this process is not once it has answered.
  end(`${rest[0]}: ${wanted === 'crash' ? process.pid : process.ppid}\n`);
} else if (verb === 'spawn') end('a log line\n');
else if (verb === 'shutdown') {
  if (device.state === 'Shutdown') end('Unable to shutdown device in current state: Shutdown\n', 149);
  device.state = 'Shutdown';
  save();
  end();
} else if (verb === 'delete') {
  if (fake.stubborn) end('Unable to delete\n', 1);
  for (const list of Object.values(devices)) {
    const i = list.indexOf(device);
    if (i >= 0) list.splice(i, 1);
  }
  save();
  end();
} else end(`unexpected: ${verb}\n`, 9);

// The faults of the mock store for a journey on the host (app/test/e2e/mock_store_on_host.dart): the same code as for the
// emulator, with a folder of this computer in place of adb. Clears every fault when its input ends, and says so.
//
//   MOCK_STORE_PORT=… MOCK_STORE_CA=… MOCK_STORE_CONTROL_TOKEN=… node serve-faults.mjs <folder> <journey>
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { StoreFaults } from './store-faults.mjs';

const [folder, journey] = process.argv.slice(2);
const env = process.env;
const faults = new StoreFaults({ port: Number(env.MOCK_STORE_PORT), caFile: env.MOCK_STORE_CA, token: env.MOCK_STORE_CONTROL_TOKEN });
const target = {
  read: async (file) => (existsSync(join(folder, file)) ? readFileSync(join(folder, file)) : null),
  answer: async (n, ok) => {
    writeFileSync(join(folder, 'fault-answer.tmp'), `${n} ${ok ? 'ok' : 'failed'}\n`);
    renameSync(join(folder, 'fault-answer.tmp'), join(folder, 'fault-answer'));
  },
};

let ended = false;
process.stdin.resume();
process.stdin.on('end', () => (ended = true));
while (!ended) {
  try {
    await faults.serve(target, journey);
  } catch (e) {
    console.error(e.message);
    process.exitCode = 1;
  }
  await new Promise((resolve) => setTimeout(resolve, 50));
}
await faults.clear();
console.log('every fault is cleared');

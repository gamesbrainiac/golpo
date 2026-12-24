// The development DNS responder (task REF-421): UDP, plain Node, no dependency. See the README, "Emulator set-up".
//   MOCK_STORE_DNS_ADDRESS (default 10.0.2.2), MOCK_STORE_DNS_BIND (default 0.0.0.0), MOCK_STORE_DNS_PORT (default 53)
// Logs one line per query (the name only) to standard output; dns.sh sends that to build/mock-store-dns.log.
import dgram from 'node:dgram';
import { handlePacket, parseAddress } from './responder.ts';

const bind = process.env['MOCK_STORE_DNS_BIND'] ?? '0.0.0.0';
const port = Number(process.env['MOCK_STORE_DNS_PORT'] ?? '53');
let address: Buffer;
try {
  address = parseAddress(process.env['MOCK_STORE_DNS_ADDRESS'] ?? '10.0.2.2');
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('MOCK_STORE_DNS_PORT is not a port');
} catch (e) {
  console.error(`mock-store-dns: ${e instanceof Error ? e.message : String(e)}`);
  process.exit(2);
}

const socket = dgram.createSocket('udp4');
socket.on('message', (msg, remote) => {
  const reply = handlePacket(msg, address);
  if (reply === null) return;
  console.log(`${new Date().toISOString()} ${reply.outcome} ${reply.name || '-'}`);
  socket.send(reply.packet, remote.port, remote.address);
});
socket.on('error', (e) => {
  console.error(`mock-store-dns: ${e.message}`);
  process.exit(1);
});
socket.bind(port, bind, () => {
  console.log(`mock-store-dns: answering the development names with ${address.join('.')} on udp ${bind}:${port}`);
});
for (const s of ['SIGTERM', 'SIGINT'] as const) process.on(s, () => process.exit(0));

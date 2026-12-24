// Asks the running responder for mock-store.golpo.test and exits 0 when it gets an answer (used by dns.sh).
//   node probe.ts <host> <port>
import dgram from 'node:dgram';

const [host = '127.0.0.1', port = '53'] = process.argv.slice(2);
const q = Buffer.concat([
  Buffer.from([0x12, 0x34, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0]),
  ...'mock-store.golpo.test'.split('.').map((l) => Buffer.concat([Buffer.from([l.length]), Buffer.from(l)])),
  Buffer.from([0, 0, 1, 0, 1]),
]);
const s = dgram.createSocket('udp4');
s.on('message', (m) => process.exit(m.length > 12 && (m.readUInt16BE(2) & 0xf) === 0 ? 0 : 1));
s.on('error', () => process.exit(1));
s.send(q, Number(port), host);
setTimeout(() => process.exit(1), 1000);

// The packet handler of the development DNS responder (task REF-421). Pure: bytes in, bytes or null out.
//
// It answers A queries for the fixed development names with one configured address and nothing else. No
// forwarding, no recursion, no wildcard, no suffix match. The reply is never larger than the query plus one
// answer record (16 bytes), so it cannot be used to amplify traffic. Anything malformed is dropped (null)
// or answered with a header-only FORMERR, never an exception.

/** The exact names answered. Kept equal to `devHostNames(fixtures: true)` in
 * packages/golpo_plugin_host/lib/src/services/dev_hosts.dart by test/dns.test.ts. */
export const DEV_NAMES: readonly string[] = [
  'mock-store.golpo.test',
  'librivox.org',
  'archive.org',
  'dn720001.ca.archive.org',
];

/** The one name answered unless the fixture names are asked for (MOCK_STORE_DNS_FIXTURES=1). */
export const STORE_NAME = 'mock-store.golpo.test';

export const TTL_SECONDS = 30;
const MAX_QUERY_BYTES = 512;
const HEADER_BYTES = 12;
const TYPE_A = 1;
const TYPE_AAAA = 28;
const CLASS_IN = 1;
const RCODE_FORMERR = 1;
const RCODE_REFUSED = 5;

export interface Reply {
  readonly packet: Buffer;
  /** Lower-case, log-safe name ('' when none was parsed), and the outcome, for the log line. */
  readonly name: string;
  readonly outcome: 'answered' | 'empty' | 'refused' | 'formerr';
}

/**
 * Parses a plainly written IPv4 address (four decimal parts, no leading zeros) and accepts it only when it is
 * loopback (127/8) or private (10/8, 172.16/12, 192.168/16). Throws otherwise.
 */
export function parseAddress(text: string): Buffer {
  const parts = text.split('.');
  const ok = parts.length === 4 && parts.every((p) => /^(0|[1-9]\d{0,2})$/.test(p) && Number(p) <= 255);
  if (!ok) throw new Error(`not a plain IPv4 address: ${JSON.stringify(text.slice(0, 40))}`);
  const [a = 0, b = 0] = parts.map(Number);
  const allowed = a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
  if (!allowed) throw new Error('the address must be loopback or private (127/8, 10/8, 172.16/12, 192.168/16)');
  return Buffer.from(parts.map(Number));
}

function header(query: Buffer, rcode: number, answers: number): Buffer {
  const h = Buffer.alloc(HEADER_BYTES);
  query.copy(h, 0, 0, 2); // id
  const rd = query.readUInt16BE(2) & 0x0100;
  h.writeUInt16BE(0x8000 | rd | rcode, 2); // QR, opcode 0, RD copied, no RA
  h.writeUInt16BE(1, 4);
  h.writeUInt16BE(answers, 6);
  return h;
}

function safeName(labels: string[]): string {
  return labels.join('.').toLowerCase().replace(/[^a-z0-9._-]/g, '?').slice(0, 100);
}

/** Handles one datagram. Returns null to drop it. `address` is the 4-byte answer. */
export function handlePacket(query: Buffer, address: Buffer, names: readonly string[] = DEV_NAMES): Reply | null {
  try {
    return handle(query, address, names);
  } catch {
    return null;
  }
}

function handle(query: Buffer, address: Buffer, names: readonly string[]): Reply | null {
  if (query.length < HEADER_BYTES || query.length > MAX_QUERY_BYTES) return null;
  const flags = query.readUInt16BE(2);
  if (flags & 0x8000) return null; // a response, not a query
  if (((flags >> 11) & 0xf) !== 0) return null; // only standard queries
  const qd = query.readUInt16BE(4);
  const an = query.readUInt16BE(6);
  const ns = query.readUInt16BE(8);
  if (qd !== 1 || an !== 0 || ns !== 0) {
    return { packet: header(query, RCODE_FORMERR, 0).fill(0, 4, 6), name: '', outcome: 'formerr' };
  }
  // Question name: labels only. A compression pointer (or a reserved label type) is not valid in a question.
  const labels: string[] = [];
  let pos = HEADER_BYTES;
  let total = 1;
  for (;;) {
    const len = query[pos];
    if (len === undefined) return formerr(query);
    pos += 1;
    if (len === 0) break;
    if (len > 63) return formerr(query); // pointer or reserved label type
    total += len + 1;
    if (total > 255 || pos + len > query.length) return formerr(query);
    labels.push(query.toString('latin1', pos, pos + len));
    pos += len;
  }
  if (pos + 4 > query.length) return formerr(query);
  const qtype = query.readUInt16BE(pos);
  const qclass = query.readUInt16BE(pos + 2);
  const end = pos + 4;
  const name = labels.join('.').toLowerCase();
  const logName = safeName(labels);
  const question = query.subarray(HEADER_BYTES, end);
  const listed = qclass === CLASS_IN && names.includes(name);
  if (!listed || (qtype !== TYPE_A && qtype !== TYPE_AAAA)) {
    return { packet: Buffer.concat([header(query, RCODE_REFUSED, 0), question]), name: logName, outcome: 'refused' };
  }
  if (qtype === TYPE_AAAA) {
    return { packet: Buffer.concat([header(query, 0, 0), question]), name: logName, outcome: 'empty' };
  }
  const answer = Buffer.alloc(16);
  answer.writeUInt16BE(0xc00c, 0); // pointer to the question name
  answer.writeUInt16BE(TYPE_A, 2);
  answer.writeUInt16BE(CLASS_IN, 4);
  answer.writeUInt32BE(TTL_SECONDS, 6);
  answer.writeUInt16BE(4, 10);
  address.copy(answer, 12);
  return { packet: Buffer.concat([header(query, 0, 1), question, answer]), name: logName, outcome: 'answered' };
}

function formerr(query: Buffer): Reply {
  return { packet: header(query, RCODE_FORMERR, 0).fill(0, 4, 6), name: '', outcome: 'formerr' };
}

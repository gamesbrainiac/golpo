import dgram from 'node:dgram';
import { readFileSync } from 'node:fs';
import { networkInterfaces } from 'node:os';
import { describe, expect, it } from 'vitest';
import type { Reply } from '../dns/responder.ts';
import { DEV_NAMES, handlePacket, parseAddress } from '../dns/responder.ts';

const ADDR = parseAddress('10.0.2.2');

function encodeName(name: string): Buffer {
  return Buffer.concat([
    ...name.split('.').map((l) => Buffer.concat([Buffer.from([l.length]), Buffer.from(l, 'latin1')])),
    Buffer.from([0]),
  ]);
}

function query(
  name: string,
  type = 1,
  o: { flags?: number; qd?: number; an?: number; ns?: number; ar?: number; cls?: number; raw?: Buffer } = {},
): Buffer {
  const h = Buffer.alloc(12);
  h.writeUInt16BE(0xbeef, 0);
  h.writeUInt16BE(o.flags ?? 0x0100, 2);
  h.writeUInt16BE(o.qd ?? 1, 4);
  h.writeUInt16BE(o.an ?? 0, 6);
  h.writeUInt16BE(o.ns ?? 0, 8);
  h.writeUInt16BE(o.ar ?? 0, 10);
  const tail = Buffer.alloc(4);
  tail.writeUInt16BE(type, 0);
  tail.writeUInt16BE(o.cls ?? 1, 2);
  return Buffer.concat([h, o.raw ?? encodeName(name), tail]);
}

function must(r: Reply | null): Reply {
  if (r === null) throw new Error('expected a reply');
  return r;
}

const rcode = (b: Buffer) => b.readUInt16BE(2) & 0xf;

describe('dev names stay in step with the app', () => {
  it('equals devHostNames(fixtures: true) in dev_hosts.dart', () => {
    const src = readFileSync(
      new URL('../../../packages/golpo_plugin_host/lib/src/services/dev_hosts.dart', import.meta.url),
      'utf8',
    );
    const store = /devMockStoreHost = '([^']+)'/.exec(src)?.[1];
    const list = /devFixtureHosts = \[([^\]]*)\]/.exec(src)?.[1] ?? '';
    const fixtures = [...list.matchAll(/'([^']+)'/g)].map((m) => m[1]);
    expect([...DEV_NAMES].sort()).toEqual([store, ...fixtures].sort());
  });
});

describe('parseAddress', () => {
  it.each(['10.0.2.2', '127.0.0.1', '192.168.1.5', '172.16.0.1', '172.31.255.1'])('accepts %s', (a) => {
    expect([...parseAddress(a)]).toEqual(a.split('.').map(Number));
  });
  it.each(['8.8.8.8', '172.32.0.1', '0x7f.0.0.1', '010.0.0.1', '127.1', '10.0.0.256', '::1', 'a.b.c.d', '', '10.0.0.1 '])(
    'refuses %j',
    (a) => {
      expect(() => parseAddress(a)).toThrow();
    },
  );
});

describe('handlePacket', () => {
  it('answers an A query for a listed name, case-insensitively, with a short TTL', () => {
    const q = query('Mock-Store.GOLPO.test');
    const r = handlePacket(q, ADDR);
    expect(r?.outcome).toBe('answered');
    const p = must(r).packet;
    expect(p.readUInt16BE(0)).toBe(0xbeef);
    expect((p[2] ?? 0) & 0x80).toBe(0x80);
    expect((p[2] ?? 0) & 0x01).toBe(1); // RD copied
    expect(rcode(p)).toBe(0);
    expect(p.readUInt16BE(6)).toBe(1);
    expect([...p.subarray(p.length - 4)]).toEqual([10, 0, 2, 2]);
    expect(p.readUInt32BE(p.length - 10)).toBe(30);
    expect(p.length).toBeLessThanOrEqual(q.length + 16);
    expect(must(r).name).toBe('mock-store.golpo.test');
  });

  it('answers every listed name', () => {
    for (const n of DEV_NAMES) expect(handlePacket(query(n), ADDR)?.outcome).toBe('answered');
  });

  it('uses the configured address', () => {
    const r = handlePacket(query('archive.org'), parseAddress('192.168.1.9'));
    expect([...must(r).packet.subarray(-4)]).toEqual([192, 168, 1, 9]);
  });

  it('answers AAAA for a listed name with an empty NOERROR', () => {
    const r = handlePacket(query('mock-store.golpo.test', 28), ADDR);
    expect(r?.outcome).toBe('empty');
    expect(rcode(must(r).packet)).toBe(0);
    expect(must(r).packet.readUInt16BE(6)).toBe(0);
  });

  it.each([
    ['other name', 'example.org', 1],
    ['subdomain of a listed name', 'www.archive.org', 1],
    ['parent of a listed name', 'golpo.test', 1],
    ['suffix lookalike', 'xarchive.org', 1],
    ['TXT for a listed name', 'archive.org', 16],
    ['ANY for a listed name', 'archive.org', 255],
    ['AAAA for another name', 'example.org', 28],
  ])('refuses %s', (_label, name, type) => {
    const r = handlePacket(query(name, type), ADDR);
    expect(r?.outcome).toBe('refused');
    expect(rcode(must(r).packet)).toBe(5);
    expect(must(r).packet.readUInt16BE(6)).toBe(0);
  });

  it('refuses a class other than IN', () => {
    expect(rcode(must(handlePacket(query('archive.org', 1, { cls: 3 }), ADDR)).packet)).toBe(5);
  });

  it('ignores extra additional records (EDNS) and does not echo them', () => {
    const q = Buffer.concat([query('archive.org', 1, { ar: 1 }), Buffer.from([0, 0, 41, 16, 0, 0, 0, 0, 0, 0, 0])]);
    const r = handlePacket(q, ADDR);
    expect(r?.outcome).toBe('answered');
    expect(must(r).packet.length).toBeLessThanOrEqual(q.length + 16);
  });

  it('drops short, empty and oversized packets', () => {
    expect(handlePacket(Buffer.alloc(0), ADDR)).toBeNull();
    expect(handlePacket(Buffer.alloc(11), ADDR)).toBeNull();
    expect(handlePacket(Buffer.concat([query('archive.org'), Buffer.alloc(600)]), ADDR)).toBeNull();
  });

  it('drops responses (QR set) and non-query opcodes', () => {
    expect(handlePacket(query('archive.org', 1, { flags: 0x8100 }), ADDR)).toBeNull();
    expect(handlePacket(query('archive.org', 1, { flags: 0x2800 }), ADDR)).toBeNull();
  });

  it('answers FORMERR, header only, to several questions or a stuffed query', () => {
    for (const o of [{ qd: 2 }, { qd: 0 }, { an: 1 }, { ns: 1 }]) {
      const q = query('archive.org', 1, o);
      const r = handlePacket(q, ADDR);
      expect(r?.outcome).toBe('formerr');
      expect(rcode(must(r).packet)).toBe(1);
      expect(must(r).packet.length).toBe(12);
    }
  });

  it('answers FORMERR to truncated questions', () => {
    const full = query('archive.org');
    for (const cut of [13, 14, 20, full.length - 1, full.length - 4]) {
      const r = handlePacket(full.subarray(0, cut), ADDR);
      expect(r === null || r.outcome === 'formerr').toBe(true);
      expect(r === null || r.packet.length <= cut + 16).toBe(true);
    }
  });

  it('answers FORMERR to a compression pointer or loop in the question', () => {
    const loop = Buffer.from([0xc0, 0x0c]); // points at itself
    const r = handlePacket(query('', 1, { raw: loop }), ADDR);
    expect(r?.outcome).toBe('formerr');
    const after = Buffer.concat([Buffer.from([3, 0x61, 0x62, 0x63]), Buffer.from([0xc0, 0x0c])]);
    expect(handlePacket(query('', 1, { raw: after }), ADDR)?.outcome).toBe('formerr');
  });

  it('answers FORMERR to a label running past the packet and to an over-long name', () => {
    expect(handlePacket(query('', 1, { raw: Buffer.from([50, 0x61]) }), ADDR)?.outcome).toBe('formerr');
    const long = Buffer.concat([...Array(5).fill(Buffer.concat([Buffer.from([60]), Buffer.alloc(60, 0x61)])), Buffer.from([0])]);
    expect(handlePacket(query('', 1, { raw: long }), ADDR)?.outcome).toBe('formerr');
  });

  it('never throws on random bytes, never replies larger than query + 16', () => {
    let seed = 12345;
    const next = () => (seed = (seed * 1103515245 + 12345) & 0x7fffffff);
    for (let i = 0; i < 5000; i++) {
      const b = Buffer.alloc(next() % 80);
      for (let j = 0; j < b.length; j++) b[j] = next() & 0xff;
      const r = handlePacket(b, ADDR);
      if (r) expect(r.packet.length).toBeLessThanOrEqual(b.length + 16);
    }
  });

  it('keeps control characters out of the logged name', () => {
    const r = handlePacket(query('', 1, { raw: encodeName('ev\u001bil.example') }), ADDR);
    expect(must(r).name).toBe('ev?il.example');
  });
});

describe('socket', () => {
  // A datagram to this computer's own network address comes from that address, as from another computer.
  const own = Object.values(networkInterfaces())
    .flat()
    .find((n) => n?.family === 'IPv4' && !n.internal)?.address;

  it.skipIf(own === undefined)('on all interfaces it drops a query that is not from loopback and logs the address', async () => {
    const { spawn } = await import('node:child_process');
    const port = 20000 + Math.floor(Math.random() * 20000);
    const child = spawn(process.execPath, [new URL('../dns/main.ts', import.meta.url).pathname], {
      env: { ...process.env, MOCK_STORE_DNS_BIND: '0.0.0.0', MOCK_STORE_DNS_PORT: String(port), MOCK_STORE_ALLOW_NETWORK: '' },
      stdio: ['ignore', 'pipe', 'inherit'],
    });
    const socket = dgram.createSocket('udp4');
    try {
      let log = '';
      const refused = new Promise<void>((resolve) =>
        child.stdout.on('data', (d: Buffer) => {
          log += d.toString();
          if (log.includes('answering ') && !log.includes('refused')) socket.send(query('mock-store.golpo.test'), port, own);
          if (log.includes('refused')) resolve();
        }),
      );
      let answers = 0;
      socket.on('message', () => (answers += 1));
      await refused;
      // An answer to a loopback query comes after anything it would have sent for the first one.
      const loopback = dgram.createSocket('udp4');
      await new Promise<void>((resolve) => {
        loopback.on('message', () => resolve());
        loopback.send(query('mock-store.golpo.test'), port, '127.0.0.1');
      });
      loopback.close();
      expect(answers).toBe(0);
      expect(log).toMatch(new RegExp(` refused peer ${own?.replaceAll('.', '\\.')}$`, 'm'));
    } finally {
      socket.close();
      child.kill();
    }
  });

  it('answers over UDP on a high loopback port', async () => {
    const { spawn } = await import('node:child_process');
    const port = 20000 + Math.floor(Math.random() * 20000);
    const child = spawn(process.execPath, [new URL('../dns/main.ts', import.meta.url).pathname], {
      env: { ...process.env, MOCK_STORE_DNS_BIND: '127.0.0.1', MOCK_STORE_DNS_PORT: String(port) },
      stdio: ['ignore', 'pipe', 'inherit'],
    });
    try {
      await new Promise<void>((resolve) => child.stdout.once('data', () => resolve()));
      const ask = (q: Buffer) =>
        new Promise<Buffer>((resolve, reject) => {
          const s = dgram.createSocket('udp4');
          const t = setTimeout(() => {
            s.close();
            reject(new Error('no reply'));
          }, 3000);
          s.on('message', (m) => {
            clearTimeout(t);
            s.close();
            resolve(m);
          });
          s.send(q, port, '127.0.0.1');
        });
      const a = await ask(query('mock-store.golpo.test'));
      expect([...a.subarray(-4)]).toEqual([10, 0, 2, 2]);
      expect(rcode(await ask(query('example.org')))).toBe(5);
    } finally {
      child.kill();
    }
  });

  it('refuses to start with a public address', async () => {
    const { spawnSync } = await import('node:child_process');
    const r = spawnSync(process.execPath, [new URL('../dns/main.ts', import.meta.url).pathname], {
      env: { ...process.env, MOCK_STORE_DNS_ADDRESS: '8.8.8.8', MOCK_STORE_DNS_PORT: '29999', MOCK_STORE_DNS_BIND: '127.0.0.1' },
      encoding: 'utf8',
    });
    expect(r.status).toBe(2);
    expect(r.stderr).toContain('loopback or private');
  });
});

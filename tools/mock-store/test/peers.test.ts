import http from 'node:http';
import net from 'node:net';
import { networkInterfaces } from 'node:os';
import { describe, expect, it } from 'vitest';
import { configFromEnv } from '../src/config.ts';
import { allowNetworkFromEnv, guardConnections, isLoopback, peerCheck } from '../src/peers.ts';
import { start } from './helpers.ts';

/** An address of this computer that is not loopback: a connection to it comes from it. None without a network. */
const own = Object.values(networkInterfaces())
  .flat()
  .find((i) => i?.family === 'IPv4' && !i.internal)?.address;

describe('peers', () => {
  it('only loopback addresses are this computer', () => {
    for (const a of ['127.0.0.1', '127.8.9.10', '::1', '::ffff:127.0.0.1']) expect(isLoopback(a), a).toBe(true);
    for (const a of [undefined, '', '10.0.2.2', '192.168.1.5', '::ffff:192.168.1.5', 'fe80::1', '::', '0.0.0.0', '127.0.0.1.example.org', '1127.0.0.1']) {
      expect(isLoopback(a), String(a)).toBe(false);
    }
  });

  it('others are refused unless MOCK_STORE_ALLOW_NETWORK=1', () => {
    expect(configFromEnv({}).allowNetwork).toBe(false);
    expect(configFromEnv({ MOCK_STORE_HOST: '0.0.0.0' }).allowNetwork).toBe(false);
    expect(configFromEnv({ MOCK_STORE_ALLOW_NETWORK: '1' }).allowNetwork).toBe(true);
    expect(() => allowNetworkFromEnv({ MOCK_STORE_ALLOW_NETWORK: 'yes' })).toThrow(/MOCK_STORE_ALLOW_NETWORK/);
  });

  it('logs each refused address once and nothing else about it', () => {
    const lines: string[] = [];
    const allowed = peerCheck(false, (l) => lines.push(l));
    expect([allowed('192.168.1.5'), allowed('192.168.1.5'), allowed('127.0.0.1'), allowed(undefined)]).toEqual([false, false, true, false]);
    expect(lines).toEqual(['refused peer 192.168.1.5', 'refused peer unknown']);
  });

  it('a refused connection is dropped before the server sees it', async () => {
    let requests = 0;
    const server = http.createServer((_req, res) => {
      requests += 1;
      res.end();
    });
    guardConnections(server, () => false);
    await new Promise<void>((done) => server.listen(0, '127.0.0.1', done));
    const { port } = server.address() as net.AddressInfo;
    const got = await new Promise<number>((done) => {
      let bytes = 0;
      const socket = net.connect(port, '127.0.0.1', () => socket.write('GET / HTTP/1.1\r\nHost: x\r\n\r\n'));
      socket.on('data', (d) => (bytes += d.length));
      socket.on('error', () => {});
      socket.on('close', () => done(bytes));
    });
    server.close();
    expect([got, requests]).toEqual([0, 0]);
  });

  it.skipIf(own === undefined)('on all interfaces the store answers loopback and refuses the network address', async () => {
    const lines: string[] = [];
    const { app } = await start({ host: '0.0.0.0', log: (l) => lines.push(l) });
    const { port } = app.server.address() as net.AddressInfo;
    expect((await fetch(`http://127.0.0.1:${port}/healthz`)).status).toBe(200);
    await expect(fetch(`http://${own}:${port}/healthz`)).rejects.toThrow();
    expect(lines.filter((l) => l.startsWith('refused'))).toEqual([`refused peer ${own}`]);
  });

  it.skipIf(own === undefined)('with MOCK_STORE_ALLOW_NETWORK=1, as in the container, the network address is answered', async () => {
    const { app } = await start({ host: '0.0.0.0', allowNetwork: true });
    const { port } = app.server.address() as net.AddressInfo;
    expect((await fetch(`http://${own}:${port}/healthz`)).status).toBe(200);
  });
});

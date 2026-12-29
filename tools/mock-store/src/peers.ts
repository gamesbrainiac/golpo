// Who may talk to the store and to the DNS responder: this computer only, whatever interface they listen on. macOS gives an
// ordinary process ports 443 and 53 on all interfaces only, and the emulator's traffic to 10.0.2.2 leaves its own process
// on this computer, so it arrives from loopback as well. MOCK_STORE_ALLOW_NETWORK=1 lets others in: the container needs it
// (its peers come from podman's network; the port is published on 127.0.0.1 only), and so does a tablet on the Wi-Fi.
import type { Server, Socket } from 'node:net';

const MAX_LOGGED = 100;

/** True for 127.0.0.0/8 and ::1, also written as an IPv4 address in IPv6. An unknown address is not loopback. */
export function isLoopback(address: string | undefined): boolean {
  const plain = (address ?? '').toLowerCase().replace(/^::ffff:/, '');
  return plain === '::1' || /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(plain);
}

/** Reads MOCK_STORE_ALLOW_NETWORK: 1, or unset. */
export function allowNetworkFromEnv(env: Readonly<Record<string, string | undefined>>): boolean {
  const flag = env['MOCK_STORE_ALLOW_NETWORK'] ?? '';
  if (flag !== '' && flag !== '0' && flag !== '1') throw new Error(`MOCK_STORE_ALLOW_NETWORK must be 1 or unset, got ${JSON.stringify(flag)}`);
  return flag === '1';
}

/** Answers whether a peer may talk to us. Each refused address is logged once, and nothing but the address. */
export function peerCheck(allowNetwork: boolean, log: (line: string) => void): (address: string | undefined) => boolean {
  const seen = new Set<string>();
  return (address) => {
    if (allowNetwork || isLoopback(address)) return true;
    const name = address ?? 'unknown';
    if (!seen.has(name) && seen.size < MAX_LOGGED) {
      seen.add(name);
      log(`refused peer ${name}`);
    }
    return false;
  };
}

/** Puts `allowed` before everything `server` does with a new connection: a refused one is dropped before TLS. */
export function guardConnections(server: Server, allowed: (address: string | undefined) => boolean): void {
  const accept = server.listeners('connection') as ((this: Server, socket: Socket) => void)[];
  server.removeAllListeners('connection');
  server.on('connection', (socket: Socket) => {
    if (!allowed(socket.remoteAddress)) {
      socket.destroy();
      return;
    }
    for (const listener of accept) listener.call(server, socket);
  });
}

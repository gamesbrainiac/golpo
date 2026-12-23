// Preloaded (NODE_OPTIONS=--require) into every node process of an "offline" scenario. It makes
// any attempt to open a network connection fail at once and writes one line per attempt to the
// file named by GOLPO_NO_NETWORK_LOG, so a scenario can prove that nothing tried the network.
// Covers TCP/TLS (net), name lookups (dns), HTTP(S) and global fetch; local IPC sockets are allowed.
'use strict';
const fs = require('node:fs');
const net = require('node:net');
const dns = require('node:dns');

const log = process.env.GOLPO_NO_NETWORK_LOG;
function attempt(what) {
  if (log) fs.appendFileSync(log, `${what}\n`);
  const error = new Error(`no network in this scenario: ${what}`);
  error.code = 'ENETUNREACH';
  return error;
}

const connect = net.Socket.prototype.connect;
net.Socket.prototype.connect = function (...args) {
  const first = args[0];
  const options = Array.isArray(first) ? first[0] : first;
  const local = typeof options === 'string' || (options && typeof options === 'object' && options.path !== undefined);
  if (local) return connect.apply(this, args);
  const target = options && typeof options === 'object' ? `${options.host ?? 'localhost'}:${options.port}` : String(options);
  throw attempt(`connect ${target}`);
};
for (const name of ['lookup', 'resolve', 'resolve4', 'resolve6']) {
  dns[name] = function (host) {
    throw attempt(`dns.${name} ${host}`);
  };
}
if (typeof globalThis.fetch === 'function') {
  globalThis.fetch = function (input) {
    return Promise.reject(attempt(`fetch ${typeof input === 'string' ? input : (input?.url ?? String(input))}`));
  };
}

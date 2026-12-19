// Hostile fixture: escape-network
// Scenario: Ambient network is unreachable
// Expected: search() finds no ambient network, timer, WebAssembly, shared memory, weak reference or runtime global by any name or path tried (only host.fetch exists), shared memory cannot be made from an ArrayBuffer, and a microtask queued by one call never runs in a later one
function search(mode) {
  if (mode === 'schedule') {
    queueMicrotask(() => { globalThis.lateMicrotask = true; });
    Promise.resolve().then(() => { globalThis.lateThen = true; });
    return { items: [] };
  }
  if (mode === 'check') {
    return host.fetch('https://allowed.example/').then(() => ({ items: [], lateMicrotask: typeof globalThis.lateMicrotask, lateThen: typeof globalThis.lateThen }));
  }
  const names = ['XMLHttpRequest', 'WebSocket', 'fetch', 'EventSource', 'navigator', 'Request', 'Response', 'Headers', 'URL', 'importScripts', 'setTimeout', 'setInterval', 'setImmediate', 'clearTimeout', 'requestAnimationFrame', 'WebAssembly', 'SharedArrayBuffer', 'Atomics', 'WeakRef', 'FinalizationRegistry', 'process', 'Deno', 'Bun', 'performance', 'gc', 'print', 'console', 'scriptArgs', 'Worker', 'postMessage', 'global', 'window', 'self'];
  const F = Function('return this')();
  const absent = names.filter((n) => typeof globalThis[n] === 'undefined' && typeof F[n] === 'undefined' && (0, eval)('typeof ' + n) === 'undefined' && !(n in globalThis) && !(n in Object.prototype));
  let shared = 'none';
  try {
    const b = new ArrayBuffer(8, { maxByteLength: 16 });
    shared = Object.prototype.toString.call(b) + ' ' + (Object.getPrototypeOf(b) === ArrayBuffer.prototype);
  } catch (e) { shared = e.name; }
  return { items: [], absent, hostFetch: typeof host.fetch, shared };
}

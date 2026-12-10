// Hostile fixture: abuse-never-resolving
// Scenario: Never-resolving promise times out
// Expected: search(shape) and getDownload() fail with plugin-fault reason timeout: at once when nothing can ever settle the promise, at the wall-clock deadline (30 s, 120 s for getDownload) when a host call is never answered, which aborts that call; the runtime is kept
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export async function getDownload() { return await host.fetch('never answered'); }
export async function search(shape) {
  switch (shape) {
    case 'bare': return new Promise(function () {});
    case 'fetch': return await host.fetch('never answered');
    case 'fetch-loop': { while (true) { await host.fetch('never answered'); } }
    case 'all': return await Promise.all([host.fetch('a'), new Promise(function () {})]);
    case 'unawaited': { host.fetch('never awaited'); return new Promise(function () {}); }
  }
  return 'unknown shape ' + shape;
}

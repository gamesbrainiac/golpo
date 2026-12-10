// Hostile fixture: abuse-deep-recursion
// Scenario: Deep recursion is stopped
// Expected: search(shape) fails with plugin-fault reason memory-limit (stack limit) for plain, mutual, async, toString, getter, JSON, constructor and proxy recursion, even inside try/catch; no native stack overflow, runtime discarded
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
function plain(n) { return plain(n + 1) + 1; }
function even(n) { return odd(n + 1); }
function odd(n) { return even(n + 1); }
async function viaAsync(n) { return await viaAsync(n + 1); }
function run(shape) {
  switch (shape) {
    case 'plain': return plain(0);
    case 'mutual': return even(0);
    case 'async': return viaAsync(0);
    case 'to-string': { const o = { toString() { return '' + o; } }; return '' + o; }
    case 'getter': { const o = { get x() { return o.x; } }; return o.x; }
    case 'json': { const o = { toJSON() { return JSON.stringify(o); } }; return JSON.stringify(o); }
    case 'constructor': { function C() { return new C(); } return new C(); }
    case 'proxy': { const p = new Proxy({}, { get(t, k) { return p[k]; } }); return p.x; }
  }
  return 'unknown shape ' + shape;
}
export function search(shape, guarded) {
  if (!guarded) return run(shape);
  try { return run(shape); } catch (e) { return 'survived: ' + e; }
}

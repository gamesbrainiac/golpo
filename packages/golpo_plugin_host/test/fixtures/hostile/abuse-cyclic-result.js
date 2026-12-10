// Hostile fixture: abuse-cyclic-result
// Scenario: Cyclic result rejected
// Expected: search(shape) fails with plugin-fault reason invalid-output for self, mutual, array and deep cycles; a shared (diamond) reference without a cycle is accepted; the runtime is kept
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export function search(shape) {
  switch (shape) {
    case 'self': { const o = {}; o.self = o; return o; }
    case 'mutual': { const a = {}; const b = { a: a }; a.b = b; return a; }
    case 'array': { const a = []; a.push(a); return a; }
    case 'deep': { let o = {}; const root = o; for (let i = 0; i < 20; i++) { o.k = {}; o = o.k; } o.back = root; return root; }
    case 'diamond': { const shared = { n: 1 }; return { a: shared, b: shared, c: [shared, shared] }; }
  }
  return 'unknown shape ' + shape;
}

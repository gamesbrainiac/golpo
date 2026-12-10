// Hostile fixture: abuse-deep-nesting
// Scenario: Deeply nested object rejected
// Expected: search(shape) fails with plugin-fault reason output-limit for objects and arrays nested 33, 1,000 or 100,000 levels deep, without exhausting host memory; nesting of 32 is accepted; the runtime is kept
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
function nestObjects(n) { let o = {}; for (let i = 0; i < n; i++) o = { k: o }; return o; }
function nestArrays(n) { let a = []; for (let i = 0; i < n; i++) a = [a]; return a; }
export function search(shape) {
  switch (shape) {
    case 'objects-1000': return nestObjects(1000);
    case 'arrays-1000': return nestArrays(1000);
    case 'objects-100000': return nestObjects(100000);
    case 'arrays-100000': return nestArrays(100000);
    case 'objects-33': return nestObjects(32);
    case 'objects-32': return nestObjects(31);
    case 'arrays-32': return nestArrays(31);
  }
  return 'unknown shape ' + shape;
}

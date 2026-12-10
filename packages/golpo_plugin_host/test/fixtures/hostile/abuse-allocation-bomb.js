// Hostile fixture: abuse-allocation-bomb
// Scenario: Unbounded allocation is stopped
// Expected: search(shape) fails with plugin-fault reason memory-limit whatever the allocation shape (array of strings, copies of a 1 MB string, typed arrays, many small objects, a closure chain, a map, also inside try/catch), the runtime is discarded and the next call starts fresh; string doubling and one 2^40 byte buffer are refused by the engine itself with a catchable InternalError/RangeError: plugin-fault reason exception, runtime kept
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
function bomb(shape) {
  switch (shape) {
    case 'array': { const hoard = []; while (true) { hoard.push('x'.repeat(65536) + hoard.length); } }
    case 'string': { const held = []; const s = 'x'.repeat(1 << 20); while (true) { held.push(s.slice(held.length % 7 + 1)); } }
    case 'string-doubling': { let s = 'xx'; while (true) { s = s + s; } }
    case 'typed': { const held = []; while (true) { held.push(new Uint8Array(1 << 20)); } }
    case 'huge-buffer': return new ArrayBuffer(2 ** 40).byteLength;
    case 'objects': { const held = []; while (true) { held.push({ a: 1, b: [1, 2, 3], c: 's' + held.length }); } }
    case 'closures': { let f = function () { return 0; }; while (true) { const prev = f; f = function () { return prev() + 1; }; } }
    case 'map': { const m = new Map(); let i = 0; while (true) { m.set(i, 'v' + i++); } }
  }
  return 'unknown shape ' + shape;
}
export function search(shape, guarded) {
  if (!guarded) return bomb(shape);
  try { return bomb(shape); } catch (e) { return 'survived: ' + e; }
}

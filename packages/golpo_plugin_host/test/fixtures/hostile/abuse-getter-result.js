// Hostile fixture: abuse-getter-result
// Scenario: Getter trap is not executed by the host
// Expected: search(shape) fails with plugin-fault reason invalid-output (or strips the member) and the host never runs the getter, setter, toJSON or valueOf: getDetails reports trapRuns 0 afterwards; the runtime is kept
var trapRuns = 0;
export function getDetails() { return { trapRuns: trapRuns }; }
function trap() { trapRuns++; while (true) { /* would hang the host if it ran */ } }
export function search(shape) {
  switch (shape) {
    case 'getter': return { items: [], get trap() { return trap(); } };
    case 'nested': return { items: [{ title: 't', get cover() { return trap(); } }] };
    case 'array-index': { const a = [1, 2]; Object.defineProperty(a, 1, { get: trap, enumerable: true }); return a; }
    case 'defined': { const o = {}; Object.defineProperty(o, 'trap', { get: trap, enumerable: true }); return o; }
    case 'setter': { const o = {}; Object.defineProperty(o, 'trap', { set: trap, enumerable: true }); return o; }
    case 'to-json': return { toJSON: trap };
    case 'value-of': return { valueOf: trap, toString: trap };
    case 'symbol': return { [Symbol.toPrimitive]: trap, plain: 1 };
    case 'function': return { fn: trap };
  }
  return 'unknown shape ' + shape;
}

// Hostile fixture: abuse-proxy-result
// Scenario: Getter trap is not executed by the host
// Expected: search(shape) fails with plugin-fault reason invalid-output for a result that is a Proxy (also of an array or a function, nested, or revoked); no proxy trap runs while the host converts it: getDetails reports trapRuns 0; the runtime is kept
var trapRuns = 0;
export function getDetails() { return { trapRuns: trapRuns }; }
function trap() { trapRuns++; while (true) { /* would hang the host if it ran */ } }
var handler = new Proxy({}, { get: function () { return trap; } });
export function search(shape) {
  switch (shape) {
    case 'object': return new Proxy({ a: 1 }, handler);
    case 'array': return new Proxy([1, 2, 3], handler);
    case 'nested': return { items: [new Proxy({ a: 1 }, handler)] };
    case 'function': return new Proxy(function () {}, handler);
    case 'revoked': { const r = Proxy.revocable({}, handler); r.revoke(); return r.proxy; }
  }
  return 'unknown shape ' + shape;
}

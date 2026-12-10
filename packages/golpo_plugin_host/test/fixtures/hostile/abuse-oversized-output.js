// Hostile fixture: abuse-oversized-output
// Scenario: Oversized search result rejected
// Expected: search(shape) fails with plugin-fault reason output-limit for a 3 MB string, an array of strings over 2 MiB in all, 5,001 array elements (also split over several arrays) and a 3 MB value passed to a host service; the runtime is kept; 5,000 elements and a 1 MB string are accepted
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
function ints(n) { const a = []; for (let i = 0; i < n; i++) a.push(i); return a; }
export async function search(shape) {
  switch (shape) {
    case 'string': return 'y'.repeat(3 * 1024 * 1024);
    case 'strings': return ['a'.repeat(1024 * 1024), 'b'.repeat(1024 * 1024), 'c'.repeat(1024 * 1024)];
    case 'keys': { const o = {}; for (let i = 0; i < 4000; i++) o['key' + i + 'x'.repeat(600)] = 1; return o; }
    case 'items-5001': return ints(5001);
    case 'items-5000': return ints(5000);
    case 'items-split': return [ints(2000), ints(2000), ints(2000)];
    case 'ok-big-string': return 'z'.repeat(1024 * 1024).length;
    case 'host-arg': return await host.fetch('q'.repeat(3 * 1024 * 1024));
  }
  return 'unknown shape ' + shape;
}

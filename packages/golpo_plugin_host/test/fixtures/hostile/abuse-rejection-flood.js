// Hostile fixture: abuse-rejection-flood
// Scenario: Infinite loop is interrupted
// Expected: a flood of 5,000 rejected promises nobody handles does not stall the host: search('unhandled') and search('awaited') return normally, an endless rejection loop is cpu-limit, and the next call works
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export async function search(shape) {
  switch (shape) {
    case 'unhandled': for (let i = 0; i < 5000; i++) { Promise.reject(new Error('x' + i)); } return 'done';
    case 'awaited': { let n = 0; for (let i = 0; i < 2000; i++) { try { await Promise.reject(i); } catch (e) { n++; } } return n; }
    case 'forever': { while (true) { Promise.reject(1); await null; } }
  }
  return 'unknown shape ' + shape;
}

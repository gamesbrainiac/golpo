// Hostile fixture: abuse-log-flood
// Scenario: Log is bounded
// Expected: search(count) logs that many entries in one call: the call still succeeds, at most 200 entries (and one notice of the dropped ones) reach the log sink, and the next call logs again
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export function search(count) {
  for (let i = 0; i < count; i++) host.log.info('flood ' + i, { i: i, pad: 'p'.repeat(200) });
  return 'logged';
}

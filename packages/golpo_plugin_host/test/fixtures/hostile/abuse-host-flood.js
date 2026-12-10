// Hostile fixture: abuse-host-flood
// Scenario: Pending fetch is aborted on timeout
// Expected: 200 host calls made at once: only 64 reach the host, the rest are refused inside the sandbox with reason host-call-limit; calls left unanswered when the call ends are aborted
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export async function search(shape) {
  const outcomes = [];
  const pending = [];
  for (let i = 0; i < 200; i++) {
    pending.push(host.fetch('f' + i).then(function () { outcomes.push('ok'); }, function (e) { outcomes.push(e.reason); }));
  }
  if (shape === 'unawaited') return 'left them pending';
  await Promise.all(pending);
  const counts = {};
  for (const o of outcomes) counts[o] = (counts[o] || 0) + 1;
  return counts;
}

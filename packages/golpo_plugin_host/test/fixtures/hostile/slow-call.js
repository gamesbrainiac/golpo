// Hostile fixture: slow-call
// Scenario: Queue overflow fails fast
// Expected: search takes about 20 s (CPU-light, waits on a host fetch); the 6th call made meanwhile fails with rate-limited; also keeps plugin A busy while plugin B runs
// STUB: nothing executes this file yet (task PLG-201); QuickJS arrives with PLG-202.
export async function search() {
  await host.fetch('https://allowed.example/takes-20-seconds');
  return { items: [] };
}

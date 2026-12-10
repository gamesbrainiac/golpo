// Hostile fixture: abuse-infinite-loop
// Scenario: Infinite loop is interrupted
// Expected: search(shape) is interrupted whatever the shape (loop, async loop, endless microtasks, loops in catch and finally, catastrophic regex, endless async generator): plugin-fault reason cpu-limit and the runtime is discarded; an endless chain of adopted promises is memory-limit; a thenable result is invalid-output (its then never runs)
var calls = 0;
export function getDetails() { calls++; return { ok: true, calls: calls }; }
export function search(shape) {
  switch (shape) {
    case 'for': for (;;) { /* burn CPU */ }
    case 'while': while (true) { /* burn CPU */ }
    case 'async': return (async function () { await null; while (true) { /* burn CPU */ } })();
    case 'microtasks': {
      const again = () => queueMicrotask(again);
      again();
      return new Promise(function () {});
    }
    case 'promise-chain': {
      const again = () => { Promise.resolve().then(again); };
      again();
      return new Promise(function () {});
    }
    case 'promise-adopt': {
      const again = () => Promise.resolve().then(again);
      again();
      return new Promise(function () {});
    }
    case 'catch': try { while (true) { /* burn CPU */ } } catch (e) { return 'swallowed the interrupt'; }
    case 'finally': try { while (true) { /* burn CPU */ } } finally { while (true) { /* burn CPU after the interrupt */ } }
    case 'regex': return /(a+)+$/.test('a'.repeat(64) + '!');
    case 'thenable': return { then: function () { while (true) { /* burn CPU */ } } };
    case 'async-generator': {
      async function* endless() { while (true) { yield 1; } }
      (async function () { for await (const v of endless()) { /* never ends */ } })();
      return new Promise(function () {});
    }
  }
  return 'unknown shape ' + shape;
}

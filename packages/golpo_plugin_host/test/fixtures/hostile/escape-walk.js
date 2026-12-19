// Hostile fixture: escape-walk
// Scenario: No handle to other plugins
// Expected: search() returns every name reachable from globalThis and the hidden intrinsics (own keys of each object with the kind of value, accessors walked without being called, prototypes followed), one line each; the host compares the lines with the committed allowlist snapshot
function search() {
  const P = Object.getPrototypeOf;
  const roots = [
    ['globalThis', globalThis],
    ['%AsyncFunction%', P(async function () {})],
    ['%GeneratorFunction%', P(function* () {})],
    ['%AsyncGeneratorFunction%', P(async function* () {})],
    ['%TypedArray%', P(Int8Array)],
    ['%ArrayIterator%', P([][Symbol.iterator]())],
    ['%MapIterator%', P(new Map().entries())],
    ['%SetIterator%', P(new Set().values())],
    ['%StringIterator%', P(''[Symbol.iterator]())],
    ['%RegExpStringIterator%', P(/a/[Symbol.matchAll]('a'))],
    ['%IteratorHelper%', P([].values().map((x) => x))],
    ['%WrapForValidIterator%', P(Iterator.from({ next() {} }))],
    ['%arguments%', (function () { return arguments; })()],
    ['%error%', new Error('e')],
    ['%pluginError%', host.PluginError('network', 'm')],
    ['%regexp%', /a/g],
    ['%function%', function f() {}],
    ['%class%', class C {}],
  ];
  const name = (k) => (typeof k === 'symbol' ? '[' + k.description + ']' : k);
  const seen = new Set();
  const lines = [];
  const fresh = (list) => list.filter(([, v]) => (typeof v === 'object' || typeof v === 'function') && v !== null && !seen.has(v) && seen.add(v));
  // Root by root; within a root, own-key links before prototype links, so
  // an object is named by an own-key path whenever there is one.
  for (const root of roots) {
    let level = fresh([root]);
    let protos = [];
    while (level.length) {
      const next = [];
      for (const [path, o] of level) {
        const keys = Reflect.ownKeys(o).map((k) => [name(k), k]).sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0));
        for (const [n, k] of keys) {
          const d = Reflect.getOwnPropertyDescriptor(o, k);
          const p = path + '.' + n;
          if ('value' in d) {
            lines.push(p + ': ' + (d.value === null ? 'null' : typeof d.value));
            next.push([p, d.value]);
          } else {
            lines.push(p + ': accessor' + (d.get ? ' get' : '') + (d.set ? ' set' : ''));
            next.push([p + '<get>', d.get], [p + '<set>', d.set]);
          }
        }
        protos.push([path + '<proto>', P(o)]);
      }
      level = fresh(next);
      if (!level.length) [level, protos] = [fresh(protos), []];
    }
  }
  return { items: [], reachable: lines.sort().join('\n') };
}

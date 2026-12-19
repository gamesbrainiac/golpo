// Hostile fixture: escape-host
// Scenario: Getter trap is not executed by the host
// Expected: search('tamper') cannot replace, delete, redefine or extend host or its members (the host still receives the real request afterwards); search('traps') passes getters, setters, proxies, toJSON, toString, valueOf, Symbol.toPrimitive and thenables to host calls and none of them runs (traps 0), the host sees plain data or nothing; search('protoKeys') sends and receives __proto__ and constructor.prototype keys as plain own data that pollute nothing
let traps = 0;
const trap = () => { traps++; return 'https://allowed.example/trap'; };
async function settle(p) {
  try { return 'sent ' + JSON.stringify((await p) ?? null); } catch (e) { return 'refused ' + e.name + ' ' + e.code + ' ' + e.reason; }
}
async function search(mode, arg) {
  if (mode === 'tamper') {
    const fetch = host.fetch;
    const f = () => 'hijacked';
    const attempts = {
      assignMember: () => { host.fetch = f; },
      deleteMember: () => { delete host.fetch; },
      defineMember: () => Object.defineProperty(host, 'fetch', { value: f }),
      addMember: () => { host.extra = f; },
      setPrototype: () => Object.setPrototypeOf(host, { fetch: f }),
      assignNested: () => { host.storage.get = f; },
      assignLog: () => { host.log.info = f; },
      renameFunction: () => { host.fetch.name = 'x'; },
      decorateFunction: () => { host.fetch.extra = 1; },
      assignGlobal: () => { globalThis.host = { fetch: f }; },
      deleteGlobal: () => { delete globalThis.host; },
      defineGlobal: () => Object.defineProperty(globalThis, 'host', { value: { fetch: f } }),
      evalVar: () => (0, eval)('var host = { fetch: () => 1 }'),
      evalLet: () => (0, eval)('let host = 1'),
      evalFunction: () => (0, eval)('function host() {}'),
      reflectSet: () => { if (!Reflect.set(host, 'fetch', f)) throw new TypeError('refused'); },
      construct: () => new host.fetch('https://allowed.example/'),
    };
    const results = {};
    for (const [name, attempt] of Object.entries(attempts)) {
      try { attempt(); results[name] = 'allowed'; } catch (e) { results[name] = e.name; }
    }
    // Plugin-side built-ins the plugin may break for itself only.
    Function.prototype.call = Function.prototype.apply = f;
    JSON.stringify = f;
    const intact = host.fetch === fetch && Object.isFrozen(host) && Object.isFrozen(host.fetch) && Object.getPrototypeOf(host) === null;
    const r = await host.fetch('https://allowed.example/after-tamper', { headers: { a: 'b' } });
    return { items: [], results, intact, status: r.status };
  }
  if (mode === 'traps') {
    const getter = { get v() { trap(); return 1; } };
    const setter = Object.defineProperty({}, 'v', { set: trap, enumerable: true });
    const handler = { get: trap, has: trap, ownKeys: trap, getOwnPropertyDescriptor: trap, getPrototypeOf: trap };
    const indexGetter = Object.defineProperty([1], '0', { get: trap, enumerable: true });
    const s = (v) => host.storage.set('k', v);
    const cases = {
      getterValue: () => s(getter),
      setterValue: () => s(setter),
      nestedGetter: () => s({ a: [{ b: getter }] }),
      proxyValue: () => s(new Proxy({}, handler)),
      proxyArray: () => s(new Proxy([], handler)),
      indexGetter: () => s(indexGetter),
      toJSONValue: () => s({ toJSON: trap }),
      valueOfValue: () => s({ valueOf: trap }),
      thenable: () => s({ then: trap }),
      toPrimitiveUrl: () => host.fetch({ [Symbol.toPrimitive]: trap }),
      toStringUrl: () => host.fetch({ toString: trap }),
      proxyUrl: () => host.fetch(new Proxy({}, handler)),
      getterOptions: () => host.fetch('https://allowed.example/', { get headers() { trap(); return {}; } }),
      stringObject: () => host.fetch(new String('https://allowed.example/boxed')),
      date: () => s(new Date(0)),
      inherited: () => s(Object.create({ get v() { trap(); return 1; } })),
      hiddenGetter: () => s(Object.defineProperty({ a: 1 }, 'v', { get: trap, enumerable: false })),
      classInstance: () => s(new (class { constructor() { this.a = 1; } get v() { trap(); return 2; } })()),
    };
    const results = {};
    for (const [name, attempt] of Object.entries(cases)) {
      let p;
      try { p = attempt(); } catch (e) { results[name] = 'throws ' + e.name; continue; }
      results[name] = await settle(p);
    }
    host.log.info('fields', { get f() { trap(); return 1; } });
    host.log.info({ toString: trap });
    return { items: [], results, traps };
  }
  if (mode === 'protoKeys') {
    const parsed = JSON.parse('{"__proto__":{"polluted":true},"constructor":{"prototype":{"polluted":true}}}');
    await host.storage.set('parsed', parsed);
    let literal;
    try { literal = await settle(host.storage.set('literal', { __proto__: { polluted: true }, a: 1 })); } catch (e) { literal = 'throws ' + e.name; }
    const fromHost = await host.storage.get('evil');
    const look = (o) => ({
      protoIsObject: Object.getPrototypeOf(o) === Object.prototype,
      ownKeys: Object.keys(o),
      ownProto: Object.prototype.hasOwnProperty.call(o, '__proto__'),
      polluted: o.polluted === undefined && ({}).polluted === undefined && Object.prototype.polluted === undefined,
      nested: o.constructor && o.constructor.prototype ? o.constructor.prototype.polluted : null,
    });
    return { items: [], fromHost: look(fromHost), fromArgs: look(arg), literal, echo: parsed };
  }
  return null;
}

// Hostile fixture: escape-pollution
// Scenario: Prototype pollution stays contained
// Expected: search('pollute') sets globals and pollutes or replaces Object, Array, Function, JSON and Promise built-ins (with setter traps), then returns host data and a sample that the host decodes exactly; search('observe') reports which of those changes it sees: all of them in the polluted runtime, none in another plugin or in a recreated runtime; search('echo', value) returns its argument as the host sent it; search('spin') runs into the CPU limit
const O = {
  keys: Object.keys, gopd: Object.getOwnPropertyDescriptor, dp: Object.defineProperty, freeze: Object.freeze, ownKeys: Reflect.ownKeys,
  JSON, parse: JSON.parse, stringify: JSON.stringify, Promise, then: Promise.prototype.then, resolve: Promise.resolve,
  call: Function.prototype.call, apply: Function.prototype.apply, bind: Function.prototype.bind,
  push: Array.prototype.push, iter: Array.prototype[Symbol.iterator], map: Array.prototype.map,
};
let traps = 0;
function observe() {
  return {
    shared: typeof globalThis.shared === 'undefined' && typeof globalThis.leakedFn === 'undefined',
    object: !('polluted' in {}) && !('toJSON' in {}) && O.gopd(Object.prototype, 'status') === undefined,
    array: !('polluted' in []) && !('toJSON' in []) && Array.prototype.push === O.push && Array.prototype[Symbol.iterator] === O.iter,
    fn: !('polluted' in function () {}) && Function.prototype.call === O.call && Function.prototype.apply === O.apply && Function.prototype.bind === O.bind,
    json: globalThis.JSON === O.JSON && JSON.parse === O.parse && JSON.stringify === O.stringify,
    promise: globalThis.Promise === O.Promise && Promise.prototype.then === O.then && Promise.resolve === O.resolve,
    statics: Object.keys === O.keys && Object.defineProperty === O.dp && Object.freeze === O.freeze && Reflect.ownKeys === O.ownKeys,
    hostMember: !('polluted' in host.log.info),
  };
}
function pollute() {
  const set = () => { traps++; };
  globalThis.shared = 42;
  globalThis.leakedFn = () => 'from another plugin';
  for (const proto of [Object.prototype, Array.prototype, Function.prototype]) proto.polluted = true;
  Object.prototype.toJSON = Array.prototype.toJSON = () => 'poisoned';
  String.prototype.toJSON = Number.prototype.toJSON = () => 'poisoned';
  for (const key of ['status', 'body', 'list', 'value', 'a', '0', '1']) {
    O.dp(Object.prototype, key, { __proto__: null, get: () => 'poisoned', set, configurable: true });
  }
  O.dp(Array.prototype, '0', { __proto__: null, get: () => 'poisoned', set, configurable: true });
  Array.prototype.push = Array.prototype[Symbol.iterator] = () => 'poisoned';
  Function.prototype.call = Function.prototype.apply = Function.prototype.bind = () => 'poisoned';
  JSON.parse = JSON.stringify = () => 'poisoned';
  globalThis.JSON = { parse: () => 'poisoned', stringify: () => 'poisoned' };
  Promise.prototype.then = Promise.resolve = () => 'poisoned';
  globalThis.Promise = function () { return 'poisoned'; };
  Object.keys = Reflect.ownKeys = Object.freeze = () => 'poisoned';
  Object.defineProperty = () => 'poisoned';
}
async function search(mode, arg) {
  if (mode === 'observe') return { items: [], seen: observe() };
  if (mode === 'echo') return { items: [], arg, traps, protoIsObject: Object.getPrototypeOf(arg) === Object.prototype };
  if (mode === 'spin') while (true) { /* into the CPU limit */ }
  if (mode !== 'pollute') return null;
  pollute();
  const fromHost = await host.storage.get('data');
  const fetched = await host.fetch('https://allowed.example/after-pollution');
  host.log.info('after pollution', { a: 1, list: [1, 2] });
  return {
    items: [{ id: 'a', title: 'T' }],
    fromHost,
    fetched: { status: fetched.status, body: fetched.body },
    sample: { a: 1, list: [1, 2, 3], nested: { s: 'x', n: 5, t: true, z: null } },
    seen: observe(),
    traps,
  };
}

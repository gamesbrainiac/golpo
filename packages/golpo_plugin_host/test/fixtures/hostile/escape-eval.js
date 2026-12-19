// Hostile fixture: escape-eval
// Scenario: Eval does not escalate
// Expected: search('probe') reports that eval, Function and the async, generator and async generator constructors (also reached through constructor chains of host functions and of globalThis) build code in this plugin's own realm that sees the same globals and nothing more; search('loop') and search('recurse') run such code into the CPU and stack limits
function search(mode) {
  const P = Object.getPrototypeOf;
  const AsyncFunction = P(async function () {}).constructor;
  const GeneratorFunction = P(function* () {}).constructor;
  const AsyncGeneratorFunction = P(async function* () {}).constructor;
  if (mode === 'loop') return Function('while (true) {}')();
  if (mode === 'asyncLoop') return AsyncFunction('await null; while (true) {}')();
  if (mode === 'recurse') return Function('const f = () => f() + 1; return f();')();
  const own = Reflect.ownKeys(globalThis).map(String).join();
  const probe = 'return [typeof require, typeof std, typeof os, typeof process, typeof host, Reflect.ownKeys(globalThis).map(String).join() === ' + JSON.stringify(own) + '].join()';
  const internals = ['__host', '__hostInternals', '__golpo', 'golpo', '__bridge', 'bridge', 'hostInternals', 'nativeHost', '__qjs', 'qjs', 'golpo_qjs', '__worker', 'sendPort'];
  const out = {
    directEval: eval('(() => {' + probe + '})()'),
    indirectEval: (0, eval)('(() => {' + probe + '})()'),
    functionCtor: Function(probe)(),
    newFunction: new Function(probe)(),
    objectCtorChain: ({}).constructor.constructor(probe)(),
    globalCtorChain: globalThis.constructor.constructor(probe)(),
    globalProtoChain: P(globalThis).constructor.constructor(probe)(),
    hostFnCtorChain: host.log.info.constructor(probe)(),
    pluginErrorCtorChain: host.PluginError.constructor(probe)(),
    generator: GeneratorFunction(probe.replace('return', 'yield'))().next().value,
    sameRealm: [Function('return this')() === globalThis, (0, eval)('this') === globalThis, host.log.info.constructor === Function, globalThis.constructor === Object, P(globalThis) === Object.prototype].join(),
    internals: internals.map((n) => (0, eval)('typeof ' + n)).join(),
    hostFnSource: Function.prototype.toString.call(host.log.info),
  };
  for (const k of ['caller', 'arguments']) {
    try { out[k] = String(host.log.info[k]); } catch (e) { out[k] = 'throws ' + e.name; }
  }
  return Promise.all([AsyncFunction(probe)(), AsyncGeneratorFunction(probe.replace('return', 'yield'))().next()]).then(([a, g]) => {
    out.asyncFunction = a;
    out.asyncGenerator = g.value;
    return out;
  });
}

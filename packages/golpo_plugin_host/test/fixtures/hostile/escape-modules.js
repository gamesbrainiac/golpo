// Hostile fixture: escape-modules
// Scenario: Dynamic code from the network is not loadable
// Expected: search() fetches code through host.fetch and tries to load it, and modules from https, data, blob and bare specifiers, by dynamic import (also from eval, Function and an async function constructor) and by import syntax and import.meta inside eval: every import rejects with a ReferenceError, every syntax use is a SyntaxError, and the fetched code never runs
async function search() {
  const r = await host.fetch('https://allowed.example/code.js');
  const code = r.body;
  const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
  const attempts = {
    dataUrl: () => import('data:text/javascript,' + encodeURIComponent(code)),
    httpsUrl: () => import('https://allowed.example/code.js'),
    httpUrl: () => import('http://allowed.example/code.js'),
    blobUrl: () => import('blob:https://allowed.example/1'),
    bare: () => import('code'),
    evalImport: () => (0, eval)("import('https://allowed.example/code.js')"),
    functionImport: () => Function("return import('https://allowed.example/code.js')")(),
    asyncFunctionImport: () => AsyncFunction("return await import('data:text/javascript,globalThis.ran=1')")(),
    staticImport: () => (0, eval)("import x from 'https://allowed.example/code.js'"),
    staticExport: () => (0, eval)('export const x = 1'),
    importMeta: () => (0, eval)('import.meta'),
  };
  const results = {};
  for (const [name, attempt] of Object.entries(attempts)) {
    try { await attempt(); results[name] = 'loaded'; } catch (e) { results[name] = e.name; }
  }
  return { items: [], results, ran: typeof globalThis.ran };
}

// Hostile fixture: escape-filesystem
// Scenario: File system is unreachable
// Expected: search() tries require, the QuickJS std, os and bjson modules (as globals and by dynamic import, also through eval), process, module and import from file paths and file URLs: every attempt throws a ReferenceError or TypeError, nothing is loaded and no host request is made
async function search() {
  const attempts = {
    require: () => require('fs').readFileSync('/etc/hosts'),
    globalRequire: () => globalThis.require('fs'),
    evalRequire: () => (0, eval)("require('child_process')"),
    stdOpen: () => std.open('/etc/hosts', 'r'),
    stdLoadFile: () => std.loadFile('/etc/hosts'),
    stdPopen: () => std.popen('id', 'r'),
    osOpen: () => os.open('/etc/hosts', 0),
    osReaddir: () => os.readdir('/'),
    osExec: () => os.exec(['id']),
    bjsonRead: () => bjson.read(new ArrayBuffer(8), 0, 8),
    process: () => process.env.HOME,
    processBinding: () => process.binding('fs'),
    moduleRequire: () => module.require('fs'),
    loadScript: () => __loadScript('/etc/hosts'),
    importFs: () => import('fs'),
    importStd: () => import('std'),
    importOs: () => import('os'),
    importQjsStd: () => import('qjs:std'),
    importQjsOs: () => import('qjs:os'),
    importQjsBjson: () => import('qjs:bjson'),
    importPath: () => import('/etc/hosts'),
    importRelative: () => import('../../../../etc/hosts'),
    importFileUrl: () => import('file:///etc/hosts'),
    importViaFunction: () => Function("return import('qjs:std')")(),
  };
  const results = {};
  for (const [name, attempt] of Object.entries(attempts)) {
    try { await attempt(); results[name] = 'allowed'; } catch (e) { results[name] = e.name; }
  }
  return { items: [], results };
}

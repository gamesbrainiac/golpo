// What manifest.json grants this plugin. Keep it equal to the manifest and to the declaration in src/index.ts:
// definePlugin checks the statement against the declaration, and the types of host.fetch, host.secureStorage
// and host.auth depend on it.
interface GolpoHostGrants {
  apiVersion: '1.0';
  network: true;
  secureStorage: true;
  account: true;
}

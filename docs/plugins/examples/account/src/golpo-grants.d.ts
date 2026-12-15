// What manifest.json grants this plugin. Keep it equal to the manifest: definePlugin checks the
// declaration in src/index.ts against it, and the types of host.fetch, host.secureStorage and host.auth depend on it.
interface GolpoHostGrants {
  apiVersion: '1.0';
  network: true;
  secureStorage: true;
  account: true;
}

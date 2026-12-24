// The hosts the plugin may reach: the same list as `permissions.network` in manifest.json and in the declaration in
// index.ts (definePlugin needs a literal there, so a test keeps the three equal). Used to check every provider link
// before it is returned, because a descriptor the host's allowlist refuses counts as a plugin fault.
export const NETWORK_HOSTS: readonly string[] = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  '*.us.archive.org',
  '*.ca.archive.org',
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
  '*.neur.tb-cdn.st',
  '*.ceur.tb-cdn.st',
  '*.nord.tb-cdn.st',
  '*.seur.tb-cdn.st',
];

/** True when `hostname` is listed; a `*.` entry matches exactly one more label, as the host's allowlist does. */
export function isListedHost(hostname: string): boolean {
  const name = hostname.toLowerCase();
  return NETWORK_HOSTS.some((entry) =>
    entry.startsWith('*.') ? name.split('.').length === entry.split('.').length && name.endsWith(entry.slice(1)) : name === entry,
  );
}

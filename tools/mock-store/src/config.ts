import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { parseContentSecret } from './content/index.ts';
import { DEFAULT_MAX_BODY_BYTES } from './http/json.ts';
import { allowNetworkFromEnv } from './peers.ts';

export const packageDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');

export interface Config {
  /** Interface to bind. Loopback unless MOCK_STORE_HOST says otherwise (a mock store must not face a network by accident). */
  host: string;
  port: number;
  /** False: a connection from another computer is dropped, whatever `host` is (src/peers.ts). */
  allowNetwork: boolean;
  seedDir: string;
  /** Token for the admin interface. Null means the admin interface is disabled (every call answers 403). */
  controlToken: string | null;
  maxBodyBytes: number;
  /** Server certificate (PEM) and private key (PEM). Both set means HTTPS; both null means plain HTTP (opt-in, see configFromEnv). */
  tlsCertFile: string | null;
  tlsKeyFile: string | null;
  /**
   * Master secret of content protection (keys, IVs, URL signatures), from MOCK_STORE_CONTENT_SECRET (hex). Null
   * means 32 random bytes per process. Secret: never log or serve it.
   */
  contentSecret: Buffer | null;
  /** Folder with the built reference plugin package (`scripts/build-plugin.sh`), from MOCK_STORE_PLUGIN_DIR. */
  pluginDir: string;
  /**
   * Fixtures mode (src/fixtures.ts), from MOCK_STORE_FIXTURES=1; null (the default) means off. HTTPS only, and
   * its certificate for the fixture host names must be given explicitly: there is no default file.
   */
  fixtures: FixturesConfig | null;
}

export interface FixturesConfig {
  /** Folder of recorded fixtures (MOCK_STORE_FIXTURES_DIR, default the LibriVox plugin's `fixtures/`). */
  dir: string;
  /** Certificate (PEM) for exactly the fixture host names, and its key (MOCK_STORE_FIXTURES_TLS_CERT, _KEY). */
  certFile: string;
  keyFile: string;
}

export const DEFAULT_FIXTURES_DIR = join(packageDir, '..', '..', 'plugins', 'org.golpo.librivox', 'fixtures');

function fixturesFromEnv(env: Readonly<Record<string, string | undefined>>, insecure: boolean): FixturesConfig | null {
  const flag = env['MOCK_STORE_FIXTURES'] ?? '';
  const cert = env['MOCK_STORE_FIXTURES_TLS_CERT'] || null;
  const key = env['MOCK_STORE_FIXTURES_TLS_KEY'] || null;
  if (flag !== '' && flag !== '0' && flag !== '1') throw new Error(`MOCK_STORE_FIXTURES must be 1 or unset, got ${JSON.stringify(flag)}`);
  if (flag !== '1') {
    if (cert !== null || key !== null || env['MOCK_STORE_FIXTURES_DIR']) {
      throw new Error('MOCK_STORE_FIXTURES_TLS_CERT, _KEY and _DIR need MOCK_STORE_FIXTURES=1');
    }
    return null;
  }
  if (insecure) throw new Error('MOCK_STORE_FIXTURES=1 cannot be combined with MOCK_STORE_INSECURE_HTTP=1 (fixtures mode is HTTPS only)');
  if (cert === null || key === null) {
    throw new Error('MOCK_STORE_FIXTURES=1 needs MOCK_STORE_FIXTURES_TLS_CERT and MOCK_STORE_FIXTURES_TLS_KEY (a certificate for exactly the fixture host names)');
  }
  return { dir: env['MOCK_STORE_FIXTURES_DIR'] || DEFAULT_FIXTURES_DIR, certFile: cert, keyFile: key };
}

export const DEFAULT_HOST = '127.0.0.1';
export const DEFAULT_PORT = 8443;

function integer(name: string, value: string | undefined, fallback: number, min: number, max: number): number {
  if (value === undefined || value === '') return fallback;
  const n = Number(value);
  if (!Number.isInteger(n) || n < min || n > max) throw new Error(`${name} must be an integer from ${min} to ${max}, got ${JSON.stringify(value)}`);
  return n;
}

export const DEFAULT_TLS_CERT_FILE = join(packageDir, 'pki', 'server.pem');
export const DEFAULT_PLUGIN_DIR = join(packageDir, 'plugin-dist');
export const DEFAULT_TLS_KEY_FILE = join(packageDir, 'pki', 'server.key');

/** Reads the configuration from environment variables; every one is optional and has a safe default. */
export function configFromEnv(env: Readonly<Record<string, string | undefined>> = process.env): Config {
  const token = env['MOCK_STORE_CONTROL_TOKEN'];
  // HTTPS is the default: the certificate comes from MOCK_STORE_TLS_CERT and MOCK_STORE_TLS_KEY, or from
  // the files `pki/gen.sh` writes next to it. Plain HTTP exists only as the explicit opt-in
  // MOCK_STORE_INSECURE_HTTP=1 (in-process unit tests); it cannot be combined with a configured certificate.
  const insecure = env['MOCK_STORE_INSECURE_HTTP'] === '1';
  const cert = env['MOCK_STORE_TLS_CERT'] || null;
  const key = env['MOCK_STORE_TLS_KEY'] || null;
  if (insecure && (cert !== null || key !== null)) {
    throw new Error('MOCK_STORE_INSECURE_HTTP=1 cannot be combined with MOCK_STORE_TLS_CERT or MOCK_STORE_TLS_KEY');
  }
  return {
    host: env['MOCK_STORE_HOST'] || DEFAULT_HOST,
    port: integer('MOCK_STORE_PORT', env['MOCK_STORE_PORT'], DEFAULT_PORT, 0, 65535),
    allowNetwork: allowNetworkFromEnv(env),
    seedDir: env['MOCK_STORE_SEED_DIR'] || join(packageDir, 'seed'),
    controlToken: token ? token : null,
    maxBodyBytes: integer('MOCK_STORE_MAX_BODY_BYTES', env['MOCK_STORE_MAX_BODY_BYTES'], DEFAULT_MAX_BODY_BYTES, 1, 64 * 1024 * 1024),
    tlsCertFile: insecure ? null : (cert ?? DEFAULT_TLS_CERT_FILE),
    tlsKeyFile: insecure ? null : (key ?? DEFAULT_TLS_KEY_FILE),
    pluginDir: env['MOCK_STORE_PLUGIN_DIR'] || DEFAULT_PLUGIN_DIR,
    contentSecret: env['MOCK_STORE_CONTENT_SECRET'] ? parseContentSecret(env['MOCK_STORE_CONTENT_SECRET']) : null,
    fixtures: fixturesFromEnv(env, insecure),
  };
}

import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { DEFAULT_MAX_BODY_BYTES } from './http/json.ts';

export const packageDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');

export interface Config {
  /** Interface to bind. Loopback unless MOCK_STORE_HOST says otherwise (a mock store must not face a network by accident). */
  host: string;
  port: number;
  seedDir: string;
  /** Token for the admin interface. Null means the admin interface is disabled (every call answers 403). */
  controlToken: string | null;
  maxBodyBytes: number;
}

export const DEFAULT_HOST = '127.0.0.1';
export const DEFAULT_PORT = 8443;

function integer(name: string, value: string | undefined, fallback: number, min: number, max: number): number {
  if (value === undefined || value === '') return fallback;
  const n = Number(value);
  if (!Number.isInteger(n) || n < min || n > max) throw new Error(`${name} must be an integer from ${min} to ${max}, got ${JSON.stringify(value)}`);
  return n;
}

/** Reads the configuration from environment variables; every one is optional and has a safe default. */
export function configFromEnv(env: Readonly<Record<string, string | undefined>> = process.env): Config {
  const token = env['MOCK_STORE_CONTROL_TOKEN'];
  return {
    host: env['MOCK_STORE_HOST'] || DEFAULT_HOST,
    port: integer('MOCK_STORE_PORT', env['MOCK_STORE_PORT'], DEFAULT_PORT, 0, 65535),
    seedDir: env['MOCK_STORE_SEED_DIR'] || join(packageDir, 'seed'),
    controlToken: token ? token : null,
    maxBodyBytes: integer('MOCK_STORE_MAX_BODY_BYTES', env['MOCK_STORE_MAX_BODY_BYTES'], DEFAULT_MAX_BODY_BYTES, 1, 64 * 1024 * 1024),
  };
}

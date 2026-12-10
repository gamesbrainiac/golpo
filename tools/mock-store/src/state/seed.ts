import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { CatalogueSeedError, parseTitles } from './catalogue-seed.ts';
import type { CatalogueTitle } from './catalogue-seed.ts';

/** What `seed/` holds. Immutable: the state is always a deep copy of it (see store.ts). */
export interface SeedUser {
  readonly id: string;
  readonly username: string;
  readonly displayName: string;
  /** Plain text on purpose: the seed is a test fixture, never real credentials. */
  readonly password: string;
  readonly credits: number;
}

export interface SeedClient {
  readonly clientId: string;
  readonly redirectUris: readonly string[];
}

export interface Seed {
  readonly marketplaces: readonly string[];
  readonly titles: readonly CatalogueTitle[];
  readonly users: readonly SeedUser[];
  readonly clients: readonly SeedClient[];
}

export class SeedError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'SeedError';
  }
}

function readJson(dir: string, file: string): unknown {
  const path = join(dir, file);
  let text: string;
  try {
    text = readFileSync(path, 'utf8');
  } catch (e) {
    throw new SeedError(`seed file ${path} cannot be read: ${(e as Error).message}`);
  }
  try {
    return JSON.parse(text);
  } catch (e) {
    throw new SeedError(`seed file ${path} is not valid JSON: ${(e as Error).message}`);
  }
}

function isRecord(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v);
}

function record(v: unknown, where: string): Record<string, unknown> {
  if (!isRecord(v)) throw new SeedError(`${where} must be an object`);
  return v;
}

function array(v: unknown, where: string): unknown[] {
  if (!Array.isArray(v)) throw new SeedError(`${where} must be an array`);
  return v;
}

function text(v: unknown, where: string): string {
  if (typeof v !== 'string' || v.length === 0) throw new SeedError(`${where} must be a non-empty string`);
  return v;
}

function count(v: unknown, where: string): number {
  if (typeof v !== 'number' || !Number.isInteger(v) || v < 0) {
    throw new SeedError(`${where} must be a non-negative integer`);
  }
  return v;
}

function unique(values: readonly string[], where: string): void {
  const seen = new Set<string>();
  for (const v of values) {
    if (seen.has(v)) throw new SeedError(`${where} has the duplicate value ${JSON.stringify(v)}`);
    seen.add(v);
  }
}

function deepFreeze<T>(value: T): T {
  if (typeof value === 'object' && value !== null && !Object.isFrozen(value)) {
    Object.freeze(value);
    for (const child of Object.values(value)) deepFreeze(child);
  }
  return value;
}

function parseCatalogueTitles(raw: unknown[], marketplaces: string[]): CatalogueTitle[] {
  try {
    return parseTitles(raw, marketplaces);
  } catch (e) {
    if (e instanceof CatalogueSeedError) throw new SeedError(e.message);
    throw e;
  }
}

/** Loads and validates `seed/*.json`. Throws a SeedError naming the file and field of the first problem. */
export function loadSeed(dir: string): Seed {
  const catalogue = record(readJson(dir, 'catalogue.json'), 'catalogue.json');
  const marketplaces = array(catalogue['marketplaces'], 'catalogue.json: marketplaces').map((m, i) =>
    text(m, `catalogue.json: marketplaces[${i}]`),
  );
  if (marketplaces.length === 0) throw new SeedError('catalogue.json: marketplaces must not be empty');
  unique(marketplaces, 'catalogue.json: marketplaces');
  const titles = parseCatalogueTitles(array(catalogue['titles'], 'catalogue.json: titles'), marketplaces);

  const users = array(record(readJson(dir, 'users.json'), 'users.json')['users'], 'users.json: users').map((u, i) => {
    const where = `users.json: users[${i}]`;
    const r = record(u, where);
    return {
      id: text(r['id'], `${where}.id`),
      username: text(r['username'], `${where}.username`),
      displayName: text(r['displayName'], `${where}.displayName`),
      password: text(r['password'], `${where}.password`),
      credits: count(r['credits'], `${where}.credits`),
    };
  });
  unique(users.map((u) => u.id), 'users.json: id');
  unique(users.map((u) => u.username), 'users.json: username');

  const clients = array(record(readJson(dir, 'clients.json'), 'clients.json')['clients'], 'clients.json: clients').map(
    (c, i) => {
      const where = `clients.json: clients[${i}]`;
      const r = record(c, where);
      const redirectUris = array(r['redirectUris'], `${where}.redirectUris`).map((x, j) =>
        text(x, `${where}.redirectUris[${j}]`),
      );
      if (redirectUris.length === 0) throw new SeedError(`${where}.redirectUris must not be empty`);
      return { clientId: text(r['clientId'], `${where}.clientId`), redirectUris };
    },
  );
  unique(clients.map((c) => c.clientId), 'clients.json: clientId');

  return deepFreeze({ marketplaces, titles, users, clients });
}

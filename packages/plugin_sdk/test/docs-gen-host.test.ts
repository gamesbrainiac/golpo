import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { GenError, runGenCli } from '../src/docs/gen-core.js';
import { generateHostPage, hostGenerator } from '../src/docs/gen-host.js';
import { runDocsGenHostCli } from '../src/docs/gen-host-cli.js';
import { checkSamples } from '../src/docs/samples-check.js';
import { buildDocs } from '../src/docs/site.js';
import { layoutFor } from '../src/docs/paths.js';

const here = dirname(fileURLToPath(import.meta.url));
const sdkDir = resolve(here, '..');
const realDocs = resolve(here, '../../../docs/plugins');

// Every case loads the SDK types into a TypeScript program: allow for a loaded machine.
const SLOW = 120_000;
const PAGE = 'reference/host-api.md';

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-gen-'));
});

afterEach(() => {
  rmSync(scratch, { recursive: true, force: true });
});

/** A repository in a temporary folder with copies of the SDK's types and limits, and an empty docs/plugins. */
function repo(): { docs: string; types: (file: string) => string; limits: string } {
  const docs = join(scratch, 'docs', 'plugins');
  mkdirSync(docs, { recursive: true });
  const sdk = join(scratch, 'packages', 'plugin_sdk');
  cpSync(join(sdkDir, 'types'), join(sdk, 'types'), { recursive: true });
  cpSync(join(sdkDir, 'policy', 'limits.json'), join(sdk, 'policy', 'limits.json'), { recursive: true });
  return { docs, types: (file) => join(sdk, 'types', file), limits: join(sdk, 'policy', 'limits.json') };
}

function edit(path: string, from: string, to: string): void {
  const text = readFileSync(path, 'utf8');
  if (!text.includes(from)) throw new Error(`${path} does not contain ${from}`);
  writeFileSync(path, text.replace(from, to));
}

interface Run {
  readonly code: number;
  readonly out: string;
  readonly err: string;
}

function run(args: readonly string[], docs: string): Run {
  let out = '';
  let err = '';
  const code = runDocsGenHostCli(args, { docs }, (t) => (out += t), (t) => (err += t));
  return { code, out, err };
}

describe('the host API reference generator', () => {
  it('writes the same page every time, with no date and no path of the machine', () => {
    const { docs } = repo();
    const first = generateHostPage(layoutFor(docs));
    const second = generateHostPage(layoutFor(docs));
    expect(second).toBe(first);
    expect(first).not.toContain(scratch);
    expect(first).not.toMatch(/\d{4}-\d{2}-\d{2}/);
    expect(first.endsWith('\n')).toBe(true);
    expect(first.endsWith('\n\n')).toBe(false);
  }, SLOW);

  it('writes a page with front matter taken from the API version, a notice and a section per member', () => {
    const { docs } = repo();
    const text = generateHostPage(layoutFor(docs));
    expect(text.startsWith('---\ntitle: Host API reference\ntargets: "1.2"\n---\n\n# Host API reference\n')).toBe(true);
    expect(text).toContain('generated from `packages/plugin_sdk/types/host.d.ts` by `npm run docs:gen:host`');
    for (const member of [
      'apiVersion', 'PluginError', 'log', 'log.debug', 'log.info', 'log.warn', 'log.error', 'storage', 'storage.get', 'storage.set',
      'storage.remove', 'storage.keys', 'settings', 'settings.get', 'settings.all', 'fetch', 'secureStorage', 'secureStorage.get',
      'secureStorage.set', 'secureStorage.remove', 'auth', 'auth.openSignIn', 'auth.callbackUrl', 'crypto', 'crypto.randomBytes',
      'crypto.sha256',
    ]) {
      expect(text, member).toMatch(new RegExp(`\\n#{2,3} \`host\\.${member.replace('.', '\\.')}\`\\n`));
    }
  }, SLOW);

  it('renders overloads, optional parameters, the grant and limit values from limits.json', () => {
    const { docs, limits } = repo();
    const text = generateHostPage(layoutFor(docs));
    expect(text).toContain("fetch(url: string, options?: FetchOptions<'text'> | null): Promise<FetchResponse<string>>");
    expect(text).toContain('fetch(url: string, options: FetchOptions): Promise<FetchResponse<JsonValue>>');
    expect(text).toContain("new PluginError(code: 'rate-limited', message?: string, options?: PluginErrorRetryOptions<keyof ApiMinorsUpTo> | null | undefined)");
    expect(text).toContain('Granted by: a network domain in `permissions.network`.');
    expect(text).toContain('Granted by: `permissions.secureStorage: true`.');
    expect(text).toContain('- `fetchMaxConcurrent`: 6\n');
    expect(text).toContain('`readonly retryAfterSeconds?: number | undefined`');

    edit(limits, '"fetchMaxConcurrent": 6', '"fetchMaxConcurrent": 7');
    expect(generateHostPage(layoutFor(docs))).toContain('- `fetchMaxConcurrent`: 7\n');
  }, SLOW);

  it('renders a member granted by a condition that the types gain later, with its grant', () => {
    const { docs, types } = repo();
    const file = types('host.d.ts');
    edit(file, '  readonly account?: boolean;\n}', '  readonly account?: boolean;\n  /** The `pro` permission. */\n  readonly pro?: boolean;\n}');
    edit(
      file,
      '(G extends { readonly account: true }',
      `(G extends { readonly pro: true }
    ? {
        /** Pro things. */
        readonly proThing: () => Promise<null>;
      }
    : { readonly proThing: NotGranted<'host.proThing needs the pro permission'> }) &
  (G extends { readonly account: true }`,
    );
    const text = generateHostPage(layoutFor(docs));
    expect(text).toContain('\n## `host.proThing`\n');
    expect(text).toContain('Granted by: the pro permission.');
  }, SLOW);

  it('fails, naming the member, when a new host member has no doc comment', () => {
    const { docs, types } = repo();
    edit(types('host.d.ts'), '  readonly apiVersion: string;', '  readonly apiVersion: string;\n  readonly brandNew: string;');
    expect(() => generateHostPage(layoutFor(docs))).toThrow(GenError);
    expect(() => generateHostPage(layoutFor(docs))).toThrow(/host\.brandNew has no doc comment/);
    const result = run([`--docs=${docs}`], docs);
    expect(result.code).toBe(1);
    expect(result.err).toBe(`${PAGE}: host.brandNew has no doc comment: add one to packages/plugin_sdk/types/host.d.ts\n`);
  }, SLOW);

  it('fails for a nested member without a doc comment, and passes once it has one', () => {
    const { docs, types } = repo();
    edit(types('host.d.ts'), '  /** Removes the key; an absent key is ignored. Resolves to `null`. */\n', '');
    expect(() => generateHostPage(layoutFor(docs))).toThrow(/host\.storage\.remove has no doc comment/);
    edit(types('host.d.ts'), '  remove(key: string): Promise<null>;\n  /** The stored keys', '  /** Removes it. */\n  remove(key: string): Promise<null>;\n  /** The stored keys');
    expect(generateHostPage(layoutFor(docs))).toContain('Removes it.');
  }, SLOW);

  it('fails when a doc comment names a limit that limits.json lacks', () => {
    const { docs, types } = repo();
    edit(types('host.d.ts'), '(`maxStorageEntries`)', '(`maxStorageThings`)');
    expect(() => generateHostPage(layoutFor(docs))).toThrow(/limit "maxStorageThings" named in host\.storage is not in policy\/limits\.json/);
  }, SLOW);

  it('fails when a doc comment has a tag the page cannot render', () => {
    const { docs, types } = repo();
    edit(types('host.d.ts'), '  /** The stored string, or `null`. */', '  /**\n   * The stored string, or `null`.\n   * @beta\n   */');
    expect(() => generateHostPage(layoutFor(docs))).toThrow(/tag @beta/);
  }, SLOW);

  it('fails when the types do not compile', () => {
    const { docs, types } = repo();
    edit(types('host.d.ts'), '  readonly apiVersion: string;', '  readonly apiVersion: Strin;');
    expect(() => generateHostPage(layoutFor(docs))).toThrow(/host\.d\.ts:\d+: Cannot find name 'Strin'/);
  }, SLOW);

  it('renders @param, @returns and @throws tags of a doc comment', () => {
    const { docs, types } = repo();
    edit(
      types('host.d.ts'),
      '  /** The stored string, or `null`. */',
      '  /**\n   * The stored string, or `null`.\n   * @param key The key.\n   * @returns The value.\n   * @throws `invalid-argument` for a bad key.\n   */',
    );
    const text = generateHostPage(layoutFor(docs));
    expect(text).toContain('Parameters:\n\n- `key`: The key.');
    expect(text).toContain('Returns: The value.');
    expect(text).toContain('Throws:\n\n- `invalid-argument` for a bad key.');
  }, SLOW);
});

describe('npm run docs:gen:host', () => {
  it('writes the page, and --check passes on it', () => {
    const { docs } = repo();
    const written = run([`--docs=${docs}`], docs);
    expect(written).toEqual({ code: 0, out: `wrote ${PAGE}\n`, err: '' });
    expect(readFileSync(join(docs, PAGE), 'utf8')).toBe(generateHostPage(layoutFor(docs)));
    expect(run(['--docs', docs, '--check'], docs)).toEqual({ code: 0, out: `${PAGE}: up to date\n`, err: '' });
  }, SLOW);

  it('--check fails after a hand edit and names the page and the command', () => {
    const { docs } = repo();
    run([`--docs=${docs}`], docs);
    edit(join(docs, PAGE), 'Host API reference\n\n>', 'Host API reference (edited)\n\n>');
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain(`${PAGE}: generated content is out of date; run npm run docs:gen:host\n`);
    expect(result.err).toContain('first difference at line');
    expect(result.out).toBe('');
    // --check does not repair the page.
    expect(readFileSync(join(docs, PAGE), 'utf8')).toContain('(edited)');
  }, SLOW);

  it('--check fails after a signature changes in the types', () => {
    const { docs, types } = repo();
    run([`--docs=${docs}`], docs);
    edit(types('host.d.ts'), 'get(key: string): Promise<string | null>;', 'get(key: string, fallback?: string): Promise<string | null>;');
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain(`${PAGE}: generated content is out of date`);
    expect(run([`--docs=${docs}`], docs).code).toBe(0);
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(0);
  }, SLOW);

  it('--check fails after a doc comment changes in the types', () => {
    const { docs, types } = repo();
    run([`--docs=${docs}`], docs);
    edit(types('host.d.ts'), 'Removes the key. Resolves to `null`.', 'Deletes the key. Resolves to `null`.');
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(1);
  }, SLOW);

  it('--check fails when the page is missing', () => {
    const { docs } = repo();
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toBe(`${PAGE}: the generated page is missing; run npm run docs:gen:host\n`);
  }, SLOW);

  it('exits 2 for bad arguments', () => {
    const { docs } = repo();
    expect(run(['--nope'], docs).code).toBe(2);
    expect(run(['--docs'], docs).code).toBe(2);
    expect(run(['--docs='], docs).code).toBe(2);
  });

  it('prints its usage for --help', () => {
    const result = runGenCli(hostGenerator, ['--help'], { docs: 'x' }, () => undefined, () => undefined);
    expect(result).toBe(0);
  });
});

describe('the committed host API page', () => {
  it('is what the generator makes now (the drift check)', () => {
    const result = run(['--check'], realDocs);
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
  }, SLOW);

  it('passes the docs build and the sample checker', async () => {
    const { docs } = repo();
    writeFileSync(join(docs, 'README.md'), '---\ntitle: Index\ntargets: "1.0"\n---\n\n# Index\n\nSee [the host API](reference/host-api.md).\n');
    expect(run([`--docs=${docs}`], docs).code).toBe(0);
    writeFileSync(join(docs, 'reference', 'errors.md'), '---\ntitle: Errors\ntargets: "1.0"\n---\n\n# Errors\n\n## Run-time error codes\n\nStub.\n');
    const built = buildDocs({ docsDir: docs, outDir: join(scratch, 'out') });
    expect(built.diagnostics).toEqual([]);
    expect(built.ok).toBe(true);
    const samples = await checkSamples({ docsDir: docs, pages: [], verbose: false });
    expect(samples.problems).toEqual([]);
    expect(samples.counts.illustrative).toBeGreaterThan(10);

    // The same for the page in the repository.
    const real = await checkSamples({ docsDir: realDocs, pages: ['reference/host-api'], verbose: false });
    expect(real.problems).toEqual([]);
  }, SLOW);
});

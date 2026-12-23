import { cpSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { GenError, runGenCli } from '../src/docs/gen-core.js';
import { entryPointsGenerator, generateEntryPointsPage, readCapabilityMap } from '../src/docs/gen-entry-points.js';
import { runDocsGenEntryPointsCli } from '../src/docs/gen-entry-points-cli.js';
import { generateHostPage } from '../src/docs/gen-host.js';
import { loadTypeProgram } from '../src/docs/gen-ts.js';
import { layoutFor } from '../src/docs/paths.js';
import { checkSamples } from '../src/docs/samples-check.js';
import { buildDocs } from '../src/docs/site.js';
import { CAPABILITY_ENTRY_POINTS } from '../src/plugin/define-plugin.js';

const here = dirname(fileURLToPath(import.meta.url));
const sdkDir = resolve(here, '..');
const realDocs = resolve(here, '../../../docs/plugins');

// Every case loads the SDK types into a TypeScript program: allow for a loaded machine.
const SLOW = 120_000;
const PAGE = 'reference/entry-points.md';

let scratch: string;

beforeEach(() => {
  scratch = mkdtempSync(join(tmpdir(), 'golpo-docs-gen-ep-'));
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
  const code = runDocsGenEntryPointsCli(args, { docs }, (t) => (out += t), (t) => (err += t));
  return { code, out, err };
}

const ENTRY_POINTS = [
  'search', 'getDetails', 'getDownload', 'signIn', 'signOut', 'getAccount', 'acquire', 'lookupMetadata', 'pushProgress',
  'pullProgress', 'searchTexts', 'getTextDownload',
];

describe('the entry-point reference generator', () => {
  it('writes the same page every time, with no date and no path of the machine', () => {
    const { docs } = repo();
    const first = generateEntryPointsPage(layoutFor(docs));
    expect(generateEntryPointsPage(layoutFor(docs))).toBe(first);
    expect(first).not.toContain(scratch);
    expect(first).not.toMatch(/\d{4}-\d{2}-\d{2}/);
    expect(first.endsWith('\n')).toBe(true);
    expect(first.endsWith('\n\n')).toBe(false);
  }, SLOW);

  it('writes front matter, a notice, the overview, the capability table and a section per entry point', () => {
    const { docs } = repo();
    const text = generateEntryPointsPage(layoutFor(docs));
    expect(text.startsWith('---\ntitle: Entry points reference\ntargets: "1.1"\n---\n\n# Entry points reference\n')).toBe(true);
    expect(text).toContain('generated from `packages/plugin_sdk/types/entry-points.d.ts` by `npm run docs:gen:entry-points`');
    for (const name of ENTRY_POINTS) expect(text, name).toContain(`\n### \`${name}\`\n`);
    expect(text).toContain('| [`search`](#search) | `search` | One page of results. |');
    expect(text).toContain('| `account` | [`signIn`](#signin), [`signOut`](#signout), [`getAccount`](#getaccount), [`acquire`](#acquire) | none |');
    expect(text).toContain('adds no optional entry points');
    expect(text).toContain('search(query: SearchQuery, page: PageToken): Promise<SearchPage>');
    expect(text).toContain('| `page` | [`PageToken`](#pagetoken) |');
    expect(text).toContain('Deadline: 120 seconds (`pluginCallDeadlinesMs`).');
    expect(text).toContain('Deadline: 30 seconds (`pluginCallDeadlineMs`).');
    expect(text).toContain('](host-api.md#hostpluginerror)');
  }, SLOW);

  it('renders every data shape with required and optional fields, limits and content keys', () => {
    const { docs, limits } = repo();
    const text = generateEntryPointsPage(layoutFor(docs));
    for (const shape of [
      'SearchQuery', 'BookItem', 'BookDetails', 'MetadataCandidate', 'AccountSummary', 'AcquireResult', 'ProgressEntry',
      'DownloadDescriptor', 'DownloadFile', 'ContentKey', 'ContentKeyBase', 'TextItem', 'TextDownloadDescriptor',
    ]) {
      expect(text, shape).toContain(`\n### \`${shape}\`\n`);
    }
    expect(text).toContain('| `id` | `string` | required |');
    expect(text).toContain('| `narrators` | `readonly string[]` | optional |');
    expect(text).toContain('| `confidence` | `number` | required |');
    expect(text).toContain('| `files` | `readonly DownloadFile[]` ([`DownloadFile`](#downloadfile)) | required |');
    expect(text).toContain('| `contentKey` | [`ContentKey`](#contentkey) | optional |');
    expect(text).toContain('Has every field of [`BookItem`](#bookitem), and these:');
    expect(text).toContain('`aes-256-gcm`');
    expect(text).toContain('`maxGatewayQueryChars`: 256 characters');
    // `Optional` is a wrapper, not a shape of its own.
    expect(text).not.toContain('\n### `Optional`\n');

    edit(limits, '"maxGatewayQueryChars": 256', '"maxGatewayQueryChars": 257');
    expect(generateEntryPointsPage(layoutFor(docs))).toContain('`maxGatewayQueryChars`: 257 characters');
  }, SLOW);

  it('derives the capability table from the types and it equals the run-time table', () => {
    const { docs } = repo();
    const map = readCapabilityMap(loadTypeProgram(layoutFor(docs)));
    const fromTypes = Object.fromEntries(map.capabilities.map((capability) => [capability.name, [...capability.required]]));
    const runTime = Object.fromEntries(Object.entries(CAPABILITY_ENTRY_POINTS).map(([name, names]) => [name, [...names]]));
    expect(fromTypes).toEqual(runTime);
    expect(map.capabilities.every((capability) => capability.optional.length === 0)).toBe(true);
    expect(map.since).toEqual([{ version: '1.0', entryPoints: [] }]);
  }, SLOW);

  it('lists the optional entry points of a capability and of an API minor, once the types have them', () => {
    const { docs, types } = repo();
    const file = types('entry-points.d.ts');
    edit(file, "  readonly search: never;\n  readonly source: never;", "  readonly search: 'suggest';\n  readonly source: never;");
    edit(file, '  getDetails(id: ItemId): Promise<BookDetails>;', '  getDetails(id: ItemId): Promise<BookDetails>;\n\n  /**\n   * `suggest` (capability `search`): suggestions.\n   * @param text What the user typed.\n   */\n  suggest(text: string): Promise<readonly string[]>;');
    const text = generateEntryPointsPage(layoutFor(docs));
    expect(text).toContain('| `search` | [`search`](#search), [`getDetails`](#getdetails) | [`suggest`](#suggest) |');
    expect(text).toContain('\nOptional for the capability `search`.\n');
    expect(text).toContain('\nRequired for the capability `search`.\n');
  }, SLOW);

  it('fails when an entry point has no doc comment', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), '  signOut(): Promise<void>;', '  signOut(): Promise<void>;\n  brandNew(): Promise<void>;');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(GenError);
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/entry point brandNew has no doc comment/);
    const result = run([`--docs=${docs}`], docs);
    expect(result.code).toBe(1);
    expect(result.err).toBe(`${PAGE}: entry point brandNew has no doc comment: add one to packages/plugin_sdk/types/entry-points.d.ts\n`);
  }, SLOW);

  it('fails when a new entry point is missing from the capability map', () => {
    const { docs, types } = repo();
    edit(
      types('entry-points.d.ts'),
      '  signOut(): Promise<void>;',
      '  signOut(): Promise<void>;\n\n  /** `brandNew` (capability `account`): new. */\n  brandNew(): Promise<void>;',
    );
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/entry point brandNew is not in the capability map/);
  }, SLOW);

  it('fails when the doc comment names another capability than the map', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), '`getDownload` (capability `source`)', '`getDownload` (capability `account`)');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/doc comment of getDownload says capability `account`, but the capability map says `source`/);
  }, SLOW);

  it('fails for a field without a doc comment, and passes once it has one', () => {
    const { docs, types } = repo();
    edit(types('contracts.d.ts'), '  /** A number from 0 to 1. */\n', '');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/MetadataCandidate\.confidence has no doc comment: add one to packages\/plugin_sdk\/types\/contracts\.d\.ts/);
    edit(types('contracts.d.ts'), '  confidence: number;', '  /** How sure the plugin is. */\n  confidence: number;');
    expect(generateEntryPointsPage(layoutFor(docs))).toContain('How sure the plugin is.');
  }, SLOW);

  it('fails for an argument field without a doc comment and for a shape without one', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), '  /** The author the user filled in. */\n  readonly author?: string;\n  /** The narrator', '  readonly author?: string;\n  /** The narrator');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/SearchQuery\.author has no doc comment/);
  }, SLOW);

  it('fails for an argument that nothing describes', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), '   * @param since RFC 3339 UTC text (year 1000 to 2999), or `null` for all entries.\n', '');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/argument since of pullProgress has no description/);
  }, SLOW);

  it('fails when a doc comment names a limit that limits.json lacks', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), '(`maxSearchItems`)', '(`maxSearchThings`)');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/limit "maxSearchThings" named in search is not in policy\/limits\.json/);
  }, SLOW);

  it('fails when the types do not compile', () => {
    const { docs, types } = repo();
    edit(types('entry-points.d.ts'), 'Promise<SearchPage>', 'Promise<SearchPag>');
    expect(() => generateEntryPointsPage(layoutFor(docs))).toThrow(/entry-points\.d\.ts:\d+: Cannot find name 'SearchPag'/);
  }, SLOW);
});

describe('npm run docs:gen:entry-points', () => {
  it('writes the page, and --check passes on it', () => {
    const { docs } = repo();
    expect(run([`--docs=${docs}`], docs)).toEqual({ code: 0, out: `wrote ${PAGE}\n`, err: '' });
    expect(readFileSync(join(docs, PAGE), 'utf8')).toBe(generateEntryPointsPage(layoutFor(docs)));
    expect(run(['--docs', docs, '--check'], docs)).toEqual({ code: 0, out: `${PAGE}: up to date\n`, err: '' });
  }, SLOW);

  it('--check fails after a hand edit and names the page and the command', () => {
    const { docs } = repo();
    run([`--docs=${docs}`], docs);
    edit(join(docs, PAGE), '# Entry points reference\n', '# Entry points reference (edited)\n');
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toContain(`${PAGE}: generated content is out of date; run npm run docs:gen:entry-points\n`);
    expect(result.err).toContain('first difference at line');
    expect(readFileSync(join(docs, PAGE), 'utf8')).toContain('(edited)');
  }, SLOW);

  it('--check fails after a signature or a doc comment changes in the types, and passes after regeneration', () => {
    const { docs, types } = repo();
    run([`--docs=${docs}`], docs);
    edit(types('entry-points.d.ts'), 'signOut(): Promise<void>;', 'signOut(): Promise<null>;');
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(1);
    run([`--docs=${docs}`], docs);
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(0);
    edit(types('contracts.d.ts'), 'A number from 0 to 1.', 'A number from 0 to 1, as a fraction.');
    expect(run([`--docs=${docs}`, '--check'], docs).code).toBe(1);
  }, SLOW);

  it('--check fails when the page is missing', () => {
    const { docs } = repo();
    const result = run([`--docs=${docs}`, '--check'], docs);
    expect(result.code).toBe(1);
    expect(result.err).toBe(`${PAGE}: the generated page is missing; run npm run docs:gen:entry-points\n`);
  }, SLOW);

  it('exits 2 for bad arguments and prints usage for --help', () => {
    const { docs } = repo();
    expect(run(['--nope'], docs).code).toBe(2);
    expect(run(['--docs'], docs).code).toBe(2);
    expect(runGenCli(entryPointsGenerator, ['--help'], { docs: 'x' }, () => undefined, () => undefined)).toBe(0);
  });
});

describe('the committed entry-point page', () => {
  it('is what the generator makes now (the drift check)', () => {
    const result = run(['--check'], realDocs);
    expect(result.err).toBe('');
    expect(result.code).toBe(0);
  }, SLOW);

  it('leaves the host API page as it was', () => {
    expect(readFileSync(join(realDocs, 'reference', 'host-api.md'), 'utf8')).toBe(generateHostPage(layoutFor(realDocs)));
  }, SLOW);

  it('passes the docs build and the sample checker, with its links', async () => {
    const { docs } = repo();
    writeFileSync(
      join(docs, 'README.md'),
      '---\ntitle: Index\ntargets: "1.0"\n---\n\n# Index\n\nSee [the entry points](reference/entry-points.md) and [the host API](reference/host-api.md).\n',
    );
    mkdirSync(join(docs, 'reference'), { recursive: true });
    writeFileSync(join(docs, 'reference', 'host-api.md'), generateHostPage(layoutFor(docs)));
    writeFileSync(join(docs, 'reference', 'errors.md'), '---\ntitle: Errors\ntargets: "1.0"\n---\n\n# Errors\n\n## Run-time error codes\n\nStub.\n');
    expect(run([`--docs=${docs}`], docs).code).toBe(0);
    const built = buildDocs({ docsDir: docs, outDir: join(scratch, 'out') });
    expect(built.diagnostics).toEqual([]);
    expect(built.ok).toBe(true);
    const samples = await checkSamples({ docsDir: docs, pages: [], verbose: false });
    expect(samples.problems).toEqual([]);

    const real = await checkSamples({ docsDir: realDocs, pages: ['reference/entry-points'], verbose: false });
    expect(real.problems).toEqual([]);
  }, SLOW);

  it('links only to anchors that exist', () => {
    const text = readFileSync(join(realDocs, PAGE), 'utf8');
    const ids = new Set(
      [...text.matchAll(/^#{1,6} (.+)$/gm)].map((m) => (m[1] ?? '').toLowerCase().replace(/[^\p{L}\p{N}\s-]/gu, '').trim().replace(/\s+/g, '-')),
    );
    const links = [...text.matchAll(/\]\(#([^)]+)\)/g)].map((m) => m[1] ?? '');
    expect(links.length).toBeGreaterThan(30);
    expect(links.filter((id) => !ids.has(id))).toEqual([]);
    const host = readFileSync(join(realDocs, 'reference', 'host-api.md'), 'utf8');
    expect(host).toContain('\n## `host.PluginError`\n');
    expect(host).toContain('\n## Types\n');
  });
});

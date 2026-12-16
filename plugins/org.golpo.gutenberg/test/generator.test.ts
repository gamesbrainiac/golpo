import { mkdtempSync, readFileSync, existsSync, readdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterEach, describe, expect, it, vi } from 'vitest';
// @ts-expect-error the generator is a plain Node module without types
import * as gen from '../scripts/build-catalogue.mjs';

// Nothing here reaches the network: the download path only ever sees a fake fetch.
const SAMPLE = join(__dirname, 'fixtures/catalogue-sample.csv');
const dirs: string[] = [];
const scratch = () => {
  const d = mkdtempSync(join(tmpdir(), 'gutenberg-generator-test-'));
  dirs.push(d);
  return d;
};
afterEach(() => {
  while (dirs.length) rmSync(dirs.pop()!, { recursive: true, force: true });
});

const HEADER = 'Text#,Type,Issued,Title,Language,Authors,Subjects,LoCC,Bookshelves\n';
const rowsOf = (catalogue: string) => catalogue.split('\n').slice(1).map((l) => l.split('\t'));
const build = (csv: string, extra = {}) => gen.buildCatalogue(csv, { date: '2026-12-16', ...extra });

describe('generator: CSV reader', () => {
  it('reads quoted commas, doubled quotes, line breaks, CRLF and a byte order mark', () => {
    const rows = gen.parseCsv('\ufeffa,b,c\r\n"x, y","say ""hi""","line1\nline2"\r\n\r\n"",,last');
    expect(rows).toEqual([
      ['a', 'b', 'c'],
      ['x, y', 'say "hi"', 'line1\nline2'],
      ['', '', 'last'],
    ]);
  });

  it('keeps a final empty quoted field and rejects an unterminated quote', () => {
    expect(gen.parseCsv('a,b\n1,""')).toEqual([['a', 'b'], ['1', '']]);
    expect(() => gen.parseCsv('a,b\n1,"open')).toThrow(/unterminated/);
  });
});

describe('generator: the cut on the sample catalogue', () => {
  const result = build(readFileSync(SAMPLE, 'utf8'));
  const rows = rowsOf(result.catalogue);

  it('keeps only Text rows with a title, sorted by ebook number, and counts the rest', () => {
    expect(result.catalogue.split('\n')[0]).toBe('golpo-gutenberg-index 1');
    expect(rows.map((r) => r[0])).toEqual(['1', '345', '1000', '1342', '2000', '2229', '3000', '4000', '17489']);
    expect(result.counts.read).toBe(13);
    expect(result.counts.kept).toBe(9);
    expect(result.counts.dropped['not text']).toBe(3);
    expect(result.counts.dropped['missing title']).toBe(1);
    expect(result.counts.dropped['over budget']).toBe(0);
    expect(result.counts.keptPerLanguage).toEqual({ en: 4, fr: 1, de: 1, es: 1, it: 1, nl: 1, pt: 0 });
  });

  it('converts names, drops roles and dates, caps authors, and leaves anonymous works empty', () => {
    const byId = Object.fromEntries(rows.map((r) => [r[0], r]));
    expect(byId['345'][2]).toBe('Bram Stoker');
    expect(byId['2229'][2]).toBe('Johann Wolfgang von Goethe');
    expect(byId['2000'][2]).toBe('Miguel de Cervantes Saavedra');
    expect(byId['3000'][2]).toBe('Dante Alighieri');
    expect(byId['1000'][2]).toBe('');
    expect(byId['4000'][2]).toBe('Multatuli | Piet Bos | Kees Jansen');
  });

  it('cuts the subtitle line, keeps quotes and commas of a title, and takes the first language', () => {
    const byId = Object.fromEntries(rows.map((r) => [r[0], r]));
    expect(byId['17489'][1]).toBe('Les Misérables');
    expect(byId['1000'][1]).toBe('"Beowulf": An Anglo-Saxon Epic Poem, with a "quoted" word, and commas');
    expect(byId['4000'][3]).toBe('nl');
    expect(byId['345'][3]).toBe('en');
  });

  it('is byte for byte deterministic and emits strings only through JSON', () => {
    const again = build(readFileSync(SAMPLE, 'utf8'));
    expect(again.moduleText).toBe(result.moduleText);
    expect(result.moduleText).toContain(`export const CATALOGUE = ${JSON.stringify(result.catalogue)};`);
    expect(result.moduleText).toContain('export const CATALOGUE_DATE = "2026-12-16";');
  });
});

describe('generator: other drop reasons and untrusted values', () => {
  it('counts malformed, invalid, duplicate and unsupported rows', () => {
    const csv =
      HEADER +
      '10,Text,x,A,en,,,,\n' + // kept
      '10,Text,x,Again,en,,,,\n' + // duplicate
      'abc,Text,x,B,en,,,,\n' + // invalid id
      '0,Text,x,B,en,,,,\n' + // invalid id
      '11,Text,x,Kalevala,fi,,,,\n' + // unsupported language
      '12,Text,x,Short\n'; // malformed
    const r = build(csv);
    expect(rowsOf(r.catalogue)).toEqual([['10', 'A', '', 'en']]);
    expect(r.counts.dropped).toMatchObject({ 'duplicate id': 1, 'invalid id': 2, 'unsupported language': 1, 'malformed row': 1 });
  });

  it('finds columns by name in any order and fails clearly when one is missing', () => {
    const shuffled = 'Bookshelves,Language,Title,Type,Authors,Text#\n,en,Moved,Text,,7\n';
    expect(rowsOf(build(shuffled).catalogue)).toEqual([['7', 'Moved', '', 'en']]);
    expect(() => build('Text#,Type,Title,Language,Bookshelves\n')).toThrow(/lacks the column "Authors"/);
  });

  it('strips control characters and separators and caps title length at 120 code points', () => {
    const evil = `"a\u0000b\tc|d\u202ee\u200bf\ud800${'x'.repeat(200)}"`;
    const r = build(`${HEADER}20,Text,x,${evil},en,"Eve | ""Mallory"", Mal\u0007lory",,,\n`);
    const [row] = rowsOf(r.catalogue);
    expect(row[1].startsWith('a b c def')).toBe(true);
    expect(Array.from(row[1]).length).toBe(120);
    // control characters and the tab/pipe separators never survive; only the three separators remain
    expect(r.catalogue.split('\n')[1].split('\t')).toHaveLength(4);
    expect(/[\u0000-\u0008\u000b-\u001f\u202e\u200b]/.test(r.catalogue)).toBe(false);
  });

  it('cannot let a title break out of the generated string', () => {
    const r = build(`${HEADER}30,Text,x,"\`; process.exit(1); //"" \\\\ ""\n",en,,,,\n`);
    const text = r.moduleText;
    const lines = text.split('\n');
    expect(lines.filter((l) => l.startsWith('export const'))).toHaveLength(2);
    const literal = /^export const CATALOGUE = (.*);$/m.exec(text)![1];
    expect(JSON.parse(literal)).toBe(r.catalogue);
  });
});

describe('generator: byte budget', () => {
  const many = (n: number, shelf: (i: number) => string) =>
    HEADER + Array.from({ length: n }, (_, k) => `${k + 1},Text,x,Title number ${k + 1},en,"Doe, Jane",,,${shelf(k + 1)}`).join('\n') + '\n';

  it('stops at the budget, prefers specific shelves, then numbers, and counts the rest as over budget', () => {
    const csv = many(200, (i) => (i % 2 === 0 ? 'Category: Novels' : 'Category: Novels; Gothic Fiction'));
    const budget = 1500;
    const r = build(csv, { budget });
    expect(r.index.moduleBytes).toBeLessThanOrEqual(budget);
    expect(Buffer.byteLength(r.moduleText)).toBeLessThanOrEqual(budget);
    expect(r.counts.kept + r.counts.dropped['over budget']).toBe(200);
    expect(r.counts.dropped['over budget']).toBeGreaterThan(0);
    const ids = rowsOf(r.catalogue).map((row) => Number(row[0]));
    expect(ids.every((id) => id % 2 === 1)).toBe(true); // odd ids are on a specific shelf
    expect(ids).toEqual(ids.slice().sort((a, b) => a - b));
    expect(ids[0]).toBe(1);
    expect(ids).toContain(ids[ids.length - 1]);
    // adding one more row would pass the budget
    const next = Math.max(...ids) + 2;
    const nextRow = JSON.stringify(`\n${next}\tTitle number ${next}\tJane Doe\ten`).length - 2;
    expect(Buffer.byteLength(r.moduleText) + nextRow).toBeGreaterThan(budget);
  });

  it('refuses a budget above 2,000,000 bytes', () => {
    expect(() => build(many(1, () => ''), { budget: 2000001 })).toThrow(/budget/);
  });
});

describe('generator: files and the command line', () => {
  const sourceArgs = (dir: string) => ['--source', SAMPLE, '--date', '2026-12-16', '--out-index', join(dir, 'i.ts'), '--out-provenance', join(dir, 'p.json')];

  it('writes identical bytes on two runs and a provenance with counts and hashes', async () => {
    const [a, b] = [scratch(), scratch()];
    const log = vi.fn();
    await gen.main(sourceArgs(a), { log });
    await gen.main(sourceArgs(b), { log });
    expect(readFileSync(join(a, 'i.ts'))).toEqual(readFileSync(join(b, 'i.ts')));
    expect(readFileSync(join(a, 'p.json'))).toEqual(readFileSync(join(b, 'p.json')));
    const p = JSON.parse(readFileSync(join(a, 'p.json'), 'utf8'));
    expect(p.catalogueDate).toBe('2026-12-16');
    expect(p.downloadedAt).toBeNull();
    expect(p.source.sha256).toMatch(/^[0-9a-f]{64}$/);
    expect(p.rows.dropped['not text']).toBe(3);
    expect(p.index.moduleBytes).toBe(readFileSync(join(a, 'i.ts')).length);
  });

  it('refuses when the provenance file already exists, and refuses bad arguments', async () => {
    const dir = scratch();
    writeFileSync(join(dir, 'p.json'), '{}');
    await expect(gen.main(sourceArgs(dir), { log: vi.fn() })).rejects.toThrow(/already exists/);
    expect(existsSync(join(dir, 'i.ts'))).toBe(false);
    expect(() => gen.parseArgs([])).toThrow(/exactly one/);
    expect(() => gen.parseArgs(['--source', 'x'])).toThrow(/--date/);
    expect(() => gen.parseArgs(['--download', '--date', '2026-01-01'])).toThrow(/--date/);
  });
});

describe('generator: --download with a fake fetch', () => {
  const csv = readFileSync(SAMPLE);
  const fakeResponse = (status = 200) => ({
    status,
    body: (async function* () {
      yield csv.subarray(0, 100);
      yield csv.subarray(100);
    })(),
  });
  const pluginDir = join(__dirname, '..');

  it('sends exactly one GET with the contact User-Agent and records the source', async () => {
    const dir = scratch();
    const tmpRoot = scratch();
    const fetchFn = vi.fn(async () => fakeResponse());
    const p = await gen.generateByDownload({
      fetchFn,
      now: () => new Date('2026-12-17T08:09:10.123Z'),
      tmpRoot,
      indexPath: join(dir, 'i.ts'),
      provenancePath: join(dir, 'p.json'),
    });
    expect(fetchFn).toHaveBeenCalledTimes(1);
    const [url, init] = fetchFn.mock.calls[0] as unknown as [string, { method: string; headers: Record<string, string> }];
    expect(url).toBe('https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv');
    expect(init.method).toBe('GET');
    expect(init.headers['User-Agent']).toBe(gen.userAgent(pluginDir));
    expect(init.headers['User-Agent']).toContain('https://contact.invalid/golpo-gutenberg-demo');
    expect(p.downloadedAt).toBe('2026-12-17T08:09:10Z');
    expect(p.catalogueDate).toBe('2026-12-17');
    expect(p.source).toMatchObject({ url, httpStatus: 200, bytes: csv.length });
    expect(p.source.sha256).toBe(
      (await import('node:crypto')).createHash('sha256').update(csv).digest('hex'),
    );
    expect(p.rows.kept).toBe(9);
    expect(readdirSync(tmpRoot)).toEqual([]); // the source copy is deleted
    expect(existsSync(join(dir, 'p.json'))).toBe(true);
  });

  it('makes no request at all when provenance.json already exists', async () => {
    const dir = scratch();
    writeFileSync(join(dir, 'p.json'), '{}');
    const fetchFn = vi.fn(async () => fakeResponse());
    await expect(
      gen.generateByDownload({ fetchFn, tmpRoot: scratch(), indexPath: join(dir, 'i.ts'), provenancePath: join(dir, 'p.json') }),
    ).rejects.toThrow(/already exists/);
    expect(fetchFn).not.toHaveBeenCalled();
  });

  it('writes nothing and cleans up when the answer is not 200, and does not retry', async () => {
    const dir = scratch();
    const tmpRoot = scratch();
    const fetchFn = vi.fn(async () => fakeResponse(503));
    await expect(
      gen.generateByDownload({ fetchFn, tmpRoot, indexPath: join(dir, 'i.ts'), provenancePath: join(dir, 'p.json') }),
    ).rejects.toThrow(/503/);
    expect(fetchFn).toHaveBeenCalledTimes(1);
    expect(readdirSync(dir)).toEqual([]);
    expect(readdirSync(tmpRoot)).toEqual([]);
  });

  it('refuses a temporary folder inside the repository', async () => {
    const fetchFn = vi.fn(async () => fakeResponse());
    const dir = scratch();
    await expect(
      gen.generateByDownload({ fetchFn, tmpRoot: pluginDir, indexPath: join(dir, 'i.ts'), provenancePath: join(dir, 'p.json') }),
    ).rejects.toThrow(/outside the repository/);
    expect(fetchFn).not.toHaveBeenCalled();
  });
});

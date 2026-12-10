/**
 * The catalogue part of the seed (`seed/catalogue.json`, `titles`): types and strict validation.
 * Every title is public domain: the seed records who wrote it, when the author died and when it was
 * first published, and validation refuses authors who died after PUBLIC_DOMAIN_LATEST_DEATH_YEAR, so a
 * life-plus-100-years rule anywhere in the world agrees. There is no field for money: unknown fields
 * are an error, which also keeps prices out of the seed.
 */
export interface SeedChapter {
  readonly title: string;
  /** Length of the generated audio in whole seconds (the files are whole MP3 frames, up to 26 ms longer). */
  readonly durationSeconds: number;
}

export interface PublicDomain {
  readonly firstPublished: number;
  /** Death year of the author who died last. */
  readonly authorDeathYear: number;
  readonly basis: string;
}

export interface Series {
  readonly name: string;
  readonly position: number;
}

export interface CatalogueTitle {
  readonly id: string;
  readonly title: string;
  readonly authors: readonly string[];
  readonly narrators: readonly string[];
  readonly language: string;
  /** `YYYY`, `YYYY-MM` or `YYYY-MM-DD`. */
  readonly releaseDate: string;
  readonly series?: Series;
  readonly description: string;
  /** Whether the title can be acquired with one credit. Money is never an option. */
  readonly creditEligible: boolean;
  /** Marketplaces where the title is on sale, in the order of the seed's `marketplaces`. */
  readonly marketplaces: readonly string[];
  readonly publicDomain: PublicDomain;
  readonly chapters: readonly SeedChapter[];
}

export class CatalogueSeedError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'CatalogueSeedError';
  }
}

/** Authors must have died in or before this year (published 100 years ago, as of the seed's writing). */
export const PUBLIC_DOMAIN_LATEST_DEATH_YEAR = 1925;
export const MAX_CHAPTER_SECONDS = 30;
export const MAX_CHAPTERS = 50;

const ID = /^[a-z0-9][a-z0-9-]{0,63}$/;
const LANGUAGE = /^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$/;
const DATE = /^\d{4}(-(0[1-9]|1[0-2])(-(0[1-9]|[12]\d|3[01]))?)?$/;

const TITLE_FIELDS = new Set([
  'id',
  'title',
  'authors',
  'narrators',
  'language',
  'releaseDate',
  'series',
  'description',
  'creditEligible',
  'marketplaces',
  'publicDomain',
  'chapters',
]);

function fail(where: string, what: string): never {
  throw new CatalogueSeedError(`catalogue.json: ${where} ${what}`);
}

function obj(v: unknown, where: string, allowed: ReadonlySet<string>): Record<string, unknown> {
  if (typeof v !== 'object' || v === null || Array.isArray(v)) fail(where, 'must be an object');
  const r = v as Record<string, unknown>;
  for (const key of Object.keys(r)) if (!allowed.has(key)) fail(where, `has the unknown field ${JSON.stringify(key)}`);
  return r;
}

function str(v: unknown, where: string, max: number): string {
  if (typeof v !== 'string' || v.trim().length === 0) fail(where, 'must be a non-empty string');
  if ([...v].length > max) fail(where, `must be at most ${max} characters`);
  return v;
}

function int(v: unknown, where: string, min: number, max: number): number {
  if (typeof v !== 'number' || !Number.isInteger(v) || v < min || v > max) {
    fail(where, `must be an integer from ${min} to ${max}`);
  }
  return v;
}

function strings(v: unknown, where: string, max: number, maxItems: number, minItems: number): string[] {
  if (!Array.isArray(v) || v.length < minItems || v.length > maxItems) {
    fail(where, `must be an array of ${minItems} to ${maxItems} strings`);
  }
  return v.map((x, i) => str(x, `${where}[${i}]`, max));
}

/** Validates `catalogue.json: titles` against the known marketplaces. Names the first problem found. */
export function parseTitles(raw: readonly unknown[], marketplaces: readonly string[]): CatalogueTitle[] {
  const seen = new Set<string>();
  return raw.map((entry, i) => {
    const where = `titles[${i}]`;
    const r = obj(entry, where, TITLE_FIELDS);
    const id = str(r['id'], `${where}.id`, 64);
    if (!ID.test(id)) fail(`${where}.id`, 'must be lower-case letters, digits and hyphens');
    if (seen.has(id)) fail(`${where}.id`, `repeats ${JSON.stringify(id)}`);
    seen.add(id);
    const at = `titles[${id}]`;

    const language = str(r['language'], `${at}.language`, 35);
    if (!LANGUAGE.test(language)) fail(`${at}.language`, 'must be a BCP 47 tag such as "en"');
    const releaseDate = str(r['releaseDate'], `${at}.releaseDate`, 10);
    if (!DATE.test(releaseDate)) fail(`${at}.releaseDate`, 'must be YYYY, YYYY-MM or YYYY-MM-DD');
    if (typeof r['creditEligible'] !== 'boolean') fail(`${at}.creditEligible`, 'must be true or false');

    const market = strings(r['marketplaces'], `${at}.marketplaces`, 16, marketplaces.length, 1);
    for (const m of market) {
      if (!marketplaces.includes(m)) fail(`${at}.marketplaces`, `names the unknown marketplace ${JSON.stringify(m)}`);
    }
    if (new Set(market).size !== market.length) fail(`${at}.marketplaces`, 'repeats a marketplace');

    const pd = obj(r['publicDomain'], `${at}.publicDomain`, new Set(['firstPublished', 'authorDeathYear', 'basis']));
    const firstPublished = int(pd['firstPublished'], `${at}.publicDomain.firstPublished`, 1000, PUBLIC_DOMAIN_LATEST_DEATH_YEAR);
    const authorDeathYear = int(pd['authorDeathYear'], `${at}.publicDomain.authorDeathYear`, 1000, PUBLIC_DOMAIN_LATEST_DEATH_YEAR);
    const basis = str(pd['basis'], `${at}.publicDomain.basis`, 500);

    if (!Array.isArray(r['chapters']) || r['chapters'].length === 0 || r['chapters'].length > MAX_CHAPTERS) {
      fail(`${at}.chapters`, `must be an array of 1 to ${MAX_CHAPTERS} chapters`);
    }
    const chapters = (r['chapters'] as unknown[]).map((c, j) => {
      const cw = `${at}.chapters[${j}]`;
      const cr = obj(c, cw, new Set(['title', 'durationSeconds']));
      return {
        title: str(cr['title'], `${cw}.title`, 300),
        durationSeconds: int(cr['durationSeconds'], `${cw}.durationSeconds`, 1, MAX_CHAPTER_SECONDS),
      };
    });

    const base = {
      id,
      title: str(r['title'], `${at}.title`, 300),
      authors: strings(r['authors'], `${at}.authors`, 200, 20, 1),
      narrators: strings(r['narrators'], `${at}.narrators`, 200, 20, 1),
      language,
      releaseDate,
      description: str(r['description'], `${at}.description`, 10000),
      creditEligible: r['creditEligible'],
      marketplaces: marketplaces.filter((m) => market.includes(m)),
      publicDomain: { firstPublished, authorDeathYear, basis },
      chapters,
    };
    if (r['series'] === undefined) return base;
    const s = obj(r['series'], `${at}.series`, new Set(['name', 'position']));
    return { ...base, series: { name: str(s['name'], `${at}.series.name`, 200), position: int(s['position'], `${at}.series.position`, 0, 100000) } };
  });
}

export function titleDurationSeconds(title: CatalogueTitle): number {
  return title.chapters.reduce((sum, c) => sum + c.durationSeconds, 0);
}

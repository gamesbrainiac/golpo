// The info string of a fenced block in the docs: `<language> <mark> [key=value ...]`.
//
//   ts run entry=search network=books.example.org fixtures=../fixtures/search
//   ts typecheck capabilities=search
//   ts illustrative
//
// A value is bare (no spaces, no quotes) or wrapped in double quotes. The grammar is strict: an unknown mark, an
// unknown attribute, a repeated attribute, an attribute the mark does not take and a stray word are all errors.

/** The languages whose blocks must carry a mark. `typescript` and `javascript` are spellings of `ts` and `js`. */
const CHECKED_LANGUAGES: Readonly<Record<string, 'ts' | 'js'>> = {
  ts: 'ts',
  typescript: 'ts',
  js: 'js',
  javascript: 'js',
};

export const MARKS = ['run', 'typecheck', 'illustrative'] as const;
export type Mark = (typeof MARKS)[number];

/** The attributes of a mark. `illustrative` takes none: it is not compiled. */
export const ATTRIBUTES: Readonly<Record<Mark, readonly string[]>> = {
  run: ['entry', 'fixtures', 'manifest', 'capabilities', 'network', 'secureStorage', 'preamble'],
  typecheck: ['manifest', 'capabilities', 'network', 'secureStorage', 'preamble'],
  illustrative: [],
};

export interface ParsedInfo {
  /** The language as written (lower case not enforced: `TS` is a different, unchecked language). */
  readonly lang: string;
  /** The checked language this is a spelling of, or undefined for any other language. */
  readonly checked: 'ts' | 'js' | undefined;
  /** The words after the language that are not `key=value`, in order. */
  readonly words: readonly string[];
  readonly mark: Mark | undefined;
  readonly attrs: ReadonlyMap<string, string>;
  /** Everything wrong with the info string; empty when it is well formed. */
  readonly errors: readonly string[];
}

const TOKEN = /([A-Za-z][A-Za-z0-9-]*)=(?:"([^"]*)"|(\S*))|(\S+)/g;

export function parseInfo(info: string): ParsedInfo {
  const errors: string[] = [];
  const words: string[] = [];
  const pairs: { key: string; value: string }[] = [];
  for (const match of info.trim().matchAll(TOKEN)) {
    const key = match[1];
    if (key !== undefined) {
      const value = match[2] ?? match[3] ?? '';
      if (value.includes('"')) errors.push(`attribute ${key} has a quote that does not wrap the whole value`);
      else if (value === '') errors.push(`attribute ${key} needs a value`);
      else pairs.push({ key, value });
    } else {
      words.push(match[4] ?? '');
    }
  }
  const lang = words.shift() ?? '';
  const checked = CHECKED_LANGUAGES[lang];
  const attrs = new Map<string, string>();
  let mark: Mark | undefined;
  if (checked !== undefined) {
    const word = words[0];
    if (word === undefined) {
      errors.push(`unmarked ${lang} code block: add a mark after the language (${MARKS.map((m) => `${lang} ${m}`).join(', ')})`);
    } else if ((MARKS as readonly string[]).includes(word)) {
      mark = word as Mark;
      if (words.length > 1) errors.push(`unexpected "${words[1] ?? ''}" after the mark (attributes are written key=value)`);
    } else {
      errors.push(`unknown sample mark "${word}" (marks: ${MARKS.join(', ')})`);
    }
    const allowed = mark === undefined ? [] : ATTRIBUTES[mark];
    for (const { key, value } of pairs) {
      if (mark === undefined) continue;
      if (!allowed.includes(key)) {
        errors.push(
          allowed.length === 0
            ? `a ${mark} sample takes no attributes, but has ${key}`
            : `unknown attribute "${key}" for a ${mark} sample (allowed: ${allowed.join(', ')})`,
        );
      } else if (attrs.has(key)) {
        errors.push(`attribute "${key}" is given twice`);
      } else {
        attrs.set(key, value);
      }
    }
  } else {
    for (const { key, value } of pairs) attrs.set(key, value);
  }
  return { lang, checked, words, mark, attrs, errors };
}

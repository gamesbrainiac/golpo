import type { Diagnostics } from './diagnostics.js';

export interface PageMeta {
  readonly title: string;
  /** The host API version the page documents, such as "1.0". */
  readonly targets: string;
}

const KEYS: readonly string[] = ['title', 'targets'];
const KEY_VALUE = /^([a-z]+):[ \t]+(.*\S)[ \t]*$/;

export interface ParsedFrontMatter {
  /** Undefined when the front matter has an error (the error is in the diagnostics). */
  readonly meta: PageMeta | undefined;
  /** The page's lines with the front matter blanked, so line numbers stay the same. */
  readonly lines: string[];
}

/**
 * Reads the `---` block at the top of a page. Only `title` and `targets` are allowed, one `key: value` per
 * line, with a value either bare or wrapped in double quotes. Anything else is an error at its line.
 */
export function parseFrontMatter(page: string, lines: readonly string[], diag: Diagnostics): ParsedFrontMatter {
  if (lines[0] !== '---') {
    diag.add(page, 1, 'missing front matter: the page must start with a "---" block that sets title and targets');
    return { meta: undefined, lines: [...lines] };
  }
  const close = lines.indexOf('---', 1);
  if (close < 0) {
    diag.add(page, 1, 'front matter is not closed by a "---" line');
    return { meta: undefined, lines: [...lines] };
  }
  const before = diag.count;
  const values = new Map<string, string>();
  for (let i = 1; i < close; i++) {
    const text = lines[i] ?? '';
    const match = KEY_VALUE.exec(text);
    if (!match) {
      diag.add(page, i + 1, `malformed front matter line "${text}" (expected key: value)`);
      continue;
    }
    const key = match[1] ?? '';
    const raw = match[2] ?? '';
    if (!KEYS.includes(key)) {
      diag.add(page, i + 1, `unknown front matter key "${key}" (allowed: ${KEYS.join(', ')})`);
      continue;
    }
    if (values.has(key)) {
      diag.add(page, i + 1, `duplicate front matter key "${key}"`);
      continue;
    }
    const quoted = /^"([^"]*)"$/.exec(raw);
    if (!quoted && raw.includes('"')) {
      diag.add(page, i + 1, `front matter value for "${key}" has a quote that does not wrap the whole value`);
      continue;
    }
    values.set(key, quoted?.[1] ?? raw);
  }
  const title = values.get('title');
  const targets = values.get('targets');
  if (title === undefined || title.trim() === '') diag.add(page, 1, 'front matter must set a non-empty title');
  if (targets === undefined) {
    diag.add(page, 1, 'front matter must set targets (the host API version, such as "1.0")');
  } else if (!/^\d+\.\d+$/.test(targets)) {
    diag.add(page, 1, `targets must be a host API version such as "1.0", not "${targets}"`);
  }
  const blanked = lines.map((text, i) => (i <= close ? '' : text));
  if (diag.count > before || title === undefined || targets === undefined) return { meta: undefined, lines: blanked };
  return { meta: { title, targets }, lines: blanked };
}

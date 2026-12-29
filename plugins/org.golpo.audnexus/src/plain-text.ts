// The texts of the service come as HTML or as plain text; they leave the plugin as plain text.

/** Longest text looked at; the result is cut to its own limit afterwards. */
const MAX_INPUT = 40_000;

const ENTITIES: ReadonlyMap<string, string> = new Map(Object.entries({
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ', ndash: '–', mdash: '—', hellip: '…', bull: '•',
  lsquo: '‘', rsquo: '’', ldquo: '“', rdquo: '”', copy: '©', reg: '®', trade: '™', eacute: 'é', egrave: 'è', uuml: 'ü',
  ouml: 'ö', auml: 'ä', szlig: 'ß', ccedil: 'ç', ntilde: 'ñ', aacute: 'á', iacute: 'í', oacute: 'ó', uacute: 'ú',
}));

function entity(whole: string, name: string): string {
  if (!name.startsWith('#')) return ENTITIES.get(name) ?? whole;
  const code = /^#x/i.test(name) ? Number.parseInt(name.slice(2), 16) : Number(name.slice(1));
  const usable = code >= 0x20 && code <= 0x10ffff && !(code >= 0x7f && code < 0xa0) && !(code >= 0xd800 && code <= 0xdfff);
  return usable ? String.fromCodePoint(code) : ' ';
}

/** `raw` without tags, with entities resolved and paragraphs apart, at most `max` characters; `undefined` when nothing is left. */
export function plainText(raw: unknown, max: number): string | undefined {
  if (typeof raw !== 'string') return undefined;
  // `[^<>]` keeps every pattern linear: a tag never runs past the next `<`. Entities come last, so that `&lt;b&gt;`
  // stays text and is not taken for a tag.
  const text = raw
    .slice(0, MAX_INPUT)
    .replace(/\s+/g, ' ')
    .replace(/<br\b[^<>]*>/gi, '\n')
    .replace(/<li\b[^<>]*>/gi, '\n• ')
    .replace(/<\/?(?:p|div|ul|ol|h[1-6]|blockquote)\b[^<>]*>/gi, '\n\n')
    .replace(/<[/!?a-z][^<>]*>/gi, '')
    .replace(/&(#\d{1,7}|#x[0-9a-f]{1,6}|[a-z]{2,8});/gi, entity)
    .split('\n')
    .map((line) => line.replace(/\s+/g, ' ').trim())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
  return text === '' ? undefined : Array.from(text).slice(0, max).join('').trimEnd();
}

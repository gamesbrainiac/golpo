// Small text helpers for the sandbox, which has no URL, URLSearchParams or TextEncoder.

const UNRESERVED = /[A-Za-z0-9\-._~]/;

/** Percent-encodes `text` as UTF-8 for a query-string value (RFC 3986: only unreserved characters stay). */
export function encodeQueryValue(text: string): string {
  let out = '';
  for (const char of text) {
    if (UNRESERVED.test(char)) {
      out += char;
      continue;
    }
    let code = char.codePointAt(0) ?? 0xfffd;
    if (code >= 0xd800 && code <= 0xdfff) code = 0xfffd; // a lone surrogate has no UTF-8 form
    out += utf8Bytes(code)
      .map((b) => '%' + (b < 16 ? '0' : '') + b.toString(16).toUpperCase())
      .join('');
  }
  return out;
}

function utf8Bytes(code: number): number[] {
  if (code < 0x80) return [code];
  if (code < 0x800) return [0xc0 | (code >> 6), 0x80 | (code & 0x3f)];
  if (code < 0x10000) return [0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f)];
  return [0xf0 | (code >> 18), 0x80 | ((code >> 12) & 0x3f), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f)];
}

const NAMED_ENTITIES: Record<string, string> = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
  nbsp: ' ',
  rsquo: '’',
  lsquo: '‘',
  rdquo: '”',
  ldquo: '“',
  ndash: '–',
  mdash: '—',
  hellip: '…',
};

const BLOCK_TAGS = new Set(['p', 'br', 'div', 'li', 'ul', 'ol', 'tr', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote']);
const RAW_TEXT_TAGS = new Set(['script', 'style']);

function decodeEntities(text: string): string {
  return text.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z]+);/gi, (whole, ref: string) => {
    if (ref[0] === '#') {
      const code = ref[1] === 'x' || ref[1] === 'X' ? parseInt(ref.slice(2), 16) : parseInt(ref.slice(1), 10);
      return code > 0 && code <= 0x10ffff && (code < 0xd800 || code > 0xdfff) ? String.fromCodePoint(code) : ' ';
    }
    return NAMED_ENTITIES[ref.toLowerCase()] ?? whole;
  });
}

/** The index just past the `>` that ends the tag starting at `from` (quoted attribute values may hold `>`), or -1. */
function tagEnd(html: string, from: number): number {
  let quote = '';
  for (let i = from; i < html.length; i += 1) {
    const c = html[i] as string;
    if (quote !== '') {
      if (c === quote) quote = '';
    } else if (c === '"' || c === "'") quote = c;
    else if (c === '>') return i + 1;
  }
  return -1;
}

/**
 * The text of an HTML fragment, read by a small scanner (no DOM exists in the sandbox, and a tag-matching regular
 * expression leaves script text and half tags behind): tags, comments and the content of `script` and `style` are
 * dropped, an unfinished tag drops the rest, and character references are decoded once, after the markup is gone,
 * so `&lt;b&gt;` stays the visible text `<b>` and is never read as a tag. Block tags and `<br>` become line breaks.
 */
function scan(html: string): string {
  let out = '';
  let i = 0;
  while (i < html.length) {
    const lt = html.indexOf('<', i);
    if (lt === -1) {
      out += html.slice(i);
      break;
    }
    out += html.slice(i, lt);
    const next = html[lt + 1] ?? '';
    if (html.startsWith('<!--', lt)) {
      const close = html.indexOf('-->', lt + 4);
      i = close === -1 ? html.length : close + 3;
      continue;
    }
    if (!/[A-Za-z/!?]/.test(next)) {
      out += '<'; // a lone "<" ("a < b") is text
      i = lt + 1;
      continue;
    }
    const end = tagEnd(html, lt + 1);
    if (end === -1) break; // an unfinished tag: nothing after it can be trusted
    const name = /^<\/?([A-Za-z][A-Za-z0-9]*)/.exec(html.slice(lt, end))?.[1]?.toLowerCase() ?? '';
    i = end;
    if (RAW_TEXT_TAGS.has(name) && html[lt + 1] !== '/') {
      const close = new RegExp(`</${name}[\\s/>]`, 'i').exec(html.slice(i));
      if (close === null) break;
      const after = tagEnd(html, i + close.index + 2);
      i = after === -1 ? html.length : after;
    } else if (BLOCK_TAGS.has(name)) out += '\n';
  }
  return out;
}

/** Plain text on one line: the markup removed, references decoded, white space collapsed. */
export function plainText(html: string): string {
  return decodeEntities(scan(html)).replace(/\s+/g, ' ').trim();
}

/** Plain text that keeps paragraph breaks: lines trimmed, runs of blank lines cut to one. */
export function plainParagraphs(html: string): string {
  return decodeEntities(scan(html))
    .replace(/[^\S\n]+/g, ' ')
    .split('\n')
    .map((line) => line.trim())
    .join('\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

/** Cuts `text` to at most `max` code points, ending in an ellipsis when it was cut. */
export function clip(text: string, max: number): string {
  const points = Array.from(text);
  return points.length <= max ? text : points.slice(0, max - 1).join('') + '…';
}

// A small JavaScript/TypeScript lexer, just precise enough for the build checks in scan.ts.
//
// It is not a parser. It splits source text into identifiers, strings, template chunks,
// numbers, regular expressions and single-character punctuators, and it skips comments, so
// that a string or a comment that merely contains "eval(" is never mistaken for code. Its
// one hard decision is "is this `/` a division or the start of a regular expression", made
// from the previous token as usual; a regular expression that does not close on its line is
// re-read as a division, so a wrong guess never swallows the rest of a file.
//
// Template literals are handled with a stack, so `${ ... }` substitutions are tokenised as
// code. TypeScript syntax needs no special care: types only add identifiers and punctuators.

export type TokenKind = 'id' | 'str' | 'num' | 'tmpl' | 'regex' | 'punct';

export interface Token {
  readonly kind: TokenKind;
  /** Identifier name (escapes decoded), string contents (escapes decoded), or the punctuator. */
  readonly value: string;
  /** Offset of the first character in the source. */
  readonly pos: number;
}

const ID_START = /[\p{ID_Start}$_\\]/u;
const ID_PART = /[\p{ID_Continue}$‌‍\\]/u;

/** Keywords after which a `/` starts a regular expression rather than dividing. */
const REGEX_AFTER_KEYWORD = new Set([
  'return',
  'typeof',
  'instanceof',
  'in',
  'of',
  'new',
  'delete',
  'void',
  'throw',
  'case',
  'do',
  'else',
  'yield',
  'await',
]);

function regexAllowedAfter(previous: Token | undefined): boolean {
  if (previous === undefined) return true;
  switch (previous.kind) {
    case 'num':
    case 'str':
    case 'tmpl':
    case 'regex':
      return false;
    case 'id':
      return REGEX_AFTER_KEYWORD.has(previous.value);
    case 'punct':
      return previous.value !== ')' && previous.value !== ']' && previous.value !== '}';
  }
}

/** Decodes `\xHH`, `\uHHHH` and `\u{H...}` escapes; any other escape keeps its character. */
export function decodeEscapes(raw: string): string {
  if (!raw.includes('\\')) return raw;
  return raw.replace(/\\(?:x([0-9a-fA-F]{2})|u([0-9a-fA-F]{4})|u\{([0-9a-fA-F]{1,6})\}|([\s\S]))/g, (_m, x, u, braced, other) => {
    const hex = (x ?? u ?? braced) as string | undefined;
    if (hex !== undefined) {
      const code = Number.parseInt(hex, 16);
      return code <= 0x10ffff ? String.fromCodePoint(code) : '';
    }
    return other as string;
  });
}

/** Splits `source` into tokens. Never throws: unterminated constructs end at the end of input. */
export function tokenize(source: string): Token[] {
  const tokens: Token[] = [];
  const n = source.length;
  // 'brace' for a plain `{`, 'tmpl' for the `${` of a template substitution.
  const stack: ('brace' | 'tmpl')[] = [];
  let i = 0;

  if (source.startsWith('#!')) {
    while (i < n && source[i] !== '\n') i++;
  }

  /** Reads template text from `i` (just after the backtick or the closing `}`). */
  function templateChunk(): void {
    const start = i;
    while (i < n) {
      const c = source[i] as string;
      if (c === '\\') {
        i += 2;
      } else if (c === '`') {
        tokens.push({ kind: 'tmpl', value: '', pos: start });
        i++;
        return;
      } else if (c === '$' && source[i + 1] === '{') {
        tokens.push({ kind: 'tmpl', value: '', pos: start });
        i += 2;
        stack.push('tmpl');
        return;
      } else {
        i++;
      }
    }
    tokens.push({ kind: 'tmpl', value: '', pos: start });
  }

  while (i < n) {
    const c = source[i] as string;
    if (c === ' ' || c === '\t' || c === '\n' || c === '\r' || c === ' ' || c === ' ' || c === '﻿') {
      i++;
      continue;
    }
    if (c === '/' && source[i + 1] === '/') {
      while (i < n && source[i] !== '\n' && source[i] !== '\r') i++;
      continue;
    }
    if (c === '/' && source[i + 1] === '*') {
      const end = source.indexOf('*/', i + 2);
      i = end < 0 ? n : end + 2;
      continue;
    }
    if (c === '"' || c === "'") {
      const start = i;
      i++;
      while (i < n && source[i] !== c && source[i] !== '\n') i += source[i] === '\\' ? 2 : 1;
      tokens.push({ kind: 'str', value: decodeEscapes(source.slice(start + 1, Math.min(i, n))), pos: start });
      i++;
      continue;
    }
    if (c === '`') {
      i++;
      templateChunk();
      continue;
    }
    if (c === '/' && regexAllowedAfter(tokens[tokens.length - 1])) {
      let j = i + 1;
      let inClass = false;
      while (j < n && source[j] !== '\n' && source[j] !== '\r') {
        const d = source[j] as string;
        if (d === '\\') j++;
        else if (d === '[') inClass = true;
        else if (d === ']') inClass = false;
        else if (d === '/' && !inClass) break;
        j++;
      }
      if (j < n && source[j] === '/') {
        j++;
        while (j < n && /[\p{ID_Continue}$]/u.test(source[j] as string)) j++;
        tokens.push({ kind: 'regex', value: source.slice(i, j), pos: i });
        i = j;
        continue;
      }
      // Not a regular expression after all: fall through and read a division sign.
    }
    if (/[0-9]/.test(c) || (c === '.' && /[0-9]/.test(source[i + 1] ?? ''))) {
      const start = i;
      i++;
      while (i < n) {
        const d = source[i] as string;
        if (/[\w.]/.test(d)) i++;
        else if ((d === '+' || d === '-') && /[eE]/.test(source[i - 1] as string) && !/^0[xX]/.test(source.slice(start, i))) i++;
        else break;
      }
      tokens.push({ kind: 'num', value: source.slice(start, i), pos: start });
      continue;
    }
    const isPrivate = c === '#' && ID_START.test(source[i + 1] ?? '');
    if (isPrivate || ID_START.test(c)) {
      const start = i;
      i += isPrivate ? 2 : 1;
      while (i < n && ID_PART.test(source[i] as string)) {
        // `\uXXXX` and `\u{...}` escapes are part of an identifier; skip the whole escape.
        if (source[i] === '\\' && source[i + 1] === 'u') i += source[i + 2] === '{' ? 3 : 2;
        else i++;
      }
      tokens.push({ kind: 'id', value: decodeEscapes(source.slice(start, i)), pos: start });
      continue;
    }
    if (c === '{') stack.push('brace');
    if (c === '}') {
      const top = stack.pop();
      if (top === 'tmpl') {
        i++;
        templateChunk();
        continue;
      }
    }
    tokens.push({ kind: 'punct', value: c, pos: i });
    i++;
  }
  return tokens;
}

/** Converts offsets to 1-based line and column numbers. */
export class LineIndex {
  private readonly starts: number[] = [0];

  constructor(source: string) {
    for (let i = 0; i < source.length; i++) {
      const c = source.charCodeAt(i);
      if (c === 10 || c === 0x2028 || c === 0x2029 || (c === 13 && source.charCodeAt(i + 1) !== 10)) this.starts.push(i + 1);
    }
  }

  at(pos: number): { line: number; column: number } {
    let lo = 0;
    let hi = this.starts.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if ((this.starts[mid] as number) <= pos) lo = mid;
      else hi = mid - 1;
    }
    return { line: lo + 1, column: pos - (this.starts[lo] as number) + 1 };
  }
}

// Source checks for `golpo-plugin build`, run on every module that ends up in the bundle
// (the author's files and dependencies alike): dynamic code evaluation, and where each import
// specifier is written (esbuild's resolve hook gives the importing file but not the line).
//
// This is a check of the SDK build, NOT a security boundary: the engine keeps `eval` and `Function`,
// so a bundle that was built another way can still use them. The check works on a
// token stream (lexer.ts), never on raw text, so strings and comments are ignored.
//
// Detected (each reported with file, line and column):
//   - any use of the identifier `eval`: calls, `(0, eval)(...)`, aliases (`const e = eval`),
//     `globalThis.eval`, `window.eval`, `self.eval`, `global.eval` and `?.` forms, `["eval"]`
//     with a string literal (escapes such as "eval" and identifiers with escapes included)
//   - `new Function(...)`, `Function(...)`, `globalThis.Function`, `["Function"]`
//   - `x.constructor.constructor(...)`
//   - `setTimeout`/`setInterval` called with a string or template literal as the first argument
// Not detected: a reference to `Function` that is not a call or `new` (`const F = Function`),
// `["ev" + "al"]` and other computed names, `.constructor(...)` on a function value other than
// the chained form above, `Reflect.get(globalThis, "eval")`, and anything built from data at
// run time. A property or method that merely happens to be called `eval` on an author's own
// object (`obj.eval(...)`, `{ eval: 1 }`, `class A { eval() {} }`) is deliberately allowed.
import { LineIndex, type Token, tokenize } from './lexer.js';

export interface EvalUse {
  readonly line: number;
  readonly column: number;
  /** What was found, in words. */
  readonly what: string;
}

export interface ImportSite {
  readonly specifier: string;
  readonly line: number;
  readonly column: number;
}

export interface ScanResult {
  readonly evalUses: readonly EvalUse[];
  readonly imports: readonly ImportSite[];
  /** `import(x)` and `require(x)` whose specifier is not a plain string literal. */
  readonly dynamicLoads: readonly EvalUse[];
}

const GLOBAL_OBJECTS = new Set(['globalThis', 'window', 'self', 'global', 'frames', 'top', 'parent']);
const TIMERS = new Set(['setTimeout', 'setInterval']);
const MEMBER_MODIFIERS = new Set(['static', 'async', 'get', 'set', 'public', 'private', 'protected', 'override']);

/** Scans the source text of one module. `typescript` is accepted by the lexer as it is. */
export function scanSource(source: string): ScanResult {
  const t = tokenize(source);
  const lines = new LineIndex(source);
  const evalUses: EvalUse[] = [];
  const imports: ImportSite[] = [];
  const dynamicLoads: EvalUse[] = [];

  const at = (i: number): Token | undefined => (i >= 0 ? t[i] : undefined);
  const isPunct = (i: number, value: string): boolean => {
    const token = at(i);
    return token?.kind === 'punct' && token.value === value;
  };
  const isId = (i: number, value?: string): boolean => {
    const token = at(i);
    return token?.kind === 'id' && (value === undefined || token.value === value);
  };
  /** True when the member access ending at `i - 1` is on a global object (`globalThis.`, `window?.`). */
  const onGlobalObject = (i: number): boolean => {
    if (!isPunct(i - 1, '.')) return false;
    const objectIndex = isPunct(i - 2, '?') ? i - 3 : i - 2;
    const object = at(objectIndex);
    return object?.kind === 'id' && GLOBAL_OBJECTS.has(object.value);
  };
  const isMemberAccess = (i: number): boolean => isPunct(i - 1, '.');
  /** `name(...) {` introduced by `{ , ; }` or a modifier: a method definition, not a call. */
  const isMethodDefinition = (i: number): boolean => {
    if (!isPunct(i + 1, '(')) return false;
    const prev = at(i - 1);
    const introduced =
      prev !== undefined &&
      ((prev.kind === 'punct' && (prev.value === '{' || prev.value === ',' || prev.value === ';' || prev.value === '}' || prev.value === '*')) ||
        (prev.kind === 'id' && MEMBER_MODIFIERS.has(prev.value)));
    if (!introduced) return false;
    let depth = 0;
    for (let j = i + 1; j < t.length; j++) {
      if (isPunct(j, '(')) depth++;
      else if (isPunct(j, ')') && --depth === 0) return isPunct(j + 1, '{') || isPunct(j + 1, ':');
    }
    return false;
  };
  const report = (token: Token, what: string): void => {
    const { line, column } = lines.at(token.pos);
    evalUses.push({ line, column, what });
  };

  for (let i = 0; i < t.length; i++) {
    const token = t[i] as Token;

    if (token.kind === 'str') {
      const previous = at(i - 1);
      const next = at(i + 1);
      const isImportSite =
        (previous?.kind === 'id' && (previous.value === 'from' || previous.value === 'import')) ||
        (isPunct(i - 1, '(') && (isId(i - 2, 'import') || isId(i - 2, 'require') || isId(i - 2, 'resolve')));
      if (isImportSite) {
        const { line, column } = lines.at(token.pos);
        imports.push({ specifier: token.value, line, column });
      }
      if (
        isPunct(i - 1, '[') &&
        next?.kind === 'punct' &&
        next.value === ']' &&
        (token.value === 'eval' || token.value === 'Function')
      ) {
        report(token, `["${token.value}"] (computed access to ${token.value})`);
      }
      continue;
    }
    if (token.kind !== 'id') continue;

    switch (token.value) {
      case 'eval': {
        if (isMemberAccess(i)) {
          if (onGlobalObject(i)) report(token, 'global eval (`globalThis.eval`)');
        } else if (isPunct(i + 1, ':') && !isPunct(i - 1, '?')) {
          // `{ eval: 1 }`: a property key.
        } else if (!isMethodDefinition(i)) {
          report(token, '`eval`');
        }
        break;
      }
      case 'Function': {
        if (isMemberAccess(i)) {
          if (onGlobalObject(i)) report(token, 'the `Function` constructor (`globalThis.Function`)');
        } else if (isId(i - 1, 'new')) {
          report(token, '`new Function`');
        } else if (isPunct(i + 1, '(') && !isMethodDefinition(i) && !isId(i - 1, 'function')) {
          report(token, '`Function(...)`');
        }
        break;
      }
      case 'constructor': {
        if (isMemberAccess(i) && isId(i - 2, 'constructor') && isPunct(i - 3, '.') && isPunct(i + 1, '(')) {
          report(token, '`.constructor.constructor(...)` (the `Function` constructor)');
        }
        break;
      }
      case 'import':
      case 'require': {
        // `import(x)` / `require(x)` with anything but one string literal (a bundler cannot follow it).
        if (isPunct(i + 1, '(') && !isMemberAccess(i) && !isId(i - 1, 'function')) {
          const first = at(i + 2);
          const after = at(i + 3);
          const literal = first?.kind === 'str' && after?.kind === 'punct' && (after.value === ')' || after.value === ',');
          if (!literal && !isMethodDefinition(i)) {
            const { line, column } = lines.at(token.pos);
            dynamicLoads.push({ line, column, what: `\`${token.value}(...)\` with a specifier that is not a string literal` });
          }
        }
        break;
      }
      default: {
        if (TIMERS.has(token.value) && (!isMemberAccess(i) || onGlobalObject(i)) && isPunct(i + 1, '(')) {
          const first = at(i + 2);
          if (first?.kind === 'str' || first?.kind === 'tmpl') report(token, `\`${token.value}\` with a string as the code to run`);
        }
      }
    }
  }
  return { evalUses, imports, dynamicLoads };
}

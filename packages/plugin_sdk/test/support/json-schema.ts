// A small JSON Schema (2020-12) checker for the keywords the manifest schema uses. It throws on any keyword it does
// not know, so the schema cannot start using one that this checker would silently skip.
export type Schema = { readonly [key: string]: unknown };

const ANNOTATIONS = new Set(['$schema', '$id', '$defs', 'title', 'description']);

const typeOf = (v: unknown): string =>
  v === null ? 'null' : Array.isArray(v) ? 'array' : typeof v === 'number' ? (Number.isInteger(v) ? 'integer' : 'number') : typeof v;

const isType = (v: unknown, t: string): boolean => (t === 'number' ? typeOf(v) === 'number' || typeOf(v) === 'integer' : typeOf(v) === t);

const deepEqual = (a: unknown, b: unknown): boolean => JSON.stringify(a) === JSON.stringify(b);

/** Whether `value` satisfies `schema`; `root` resolves `#/$defs/...` references. */
export function validates(root: Schema, schema: Schema, value: unknown): boolean {
  for (const [keyword, arg] of Object.entries(schema)) {
    if (ANNOTATIONS.has(keyword)) continue;
    if (!check(root, schema, keyword, arg, value)) return false;
  }
  return true;
}

function check(root: Schema, schema: Schema, keyword: string, arg: unknown, value: unknown): boolean {
  const sub = (s: unknown, v: unknown): boolean => validates(root, s as Schema, v);
  const obj = typeof value === 'object' && value !== null && !Array.isArray(value) ? (value as Record<string, unknown>) : undefined;
  const list = Array.isArray(value) ? value : undefined;
  switch (keyword) {
    case '$ref': {
      const path = (arg as string).replace(/^#\//, '').split('/');
      let target: unknown = root;
      for (const part of path) target = (target as Record<string, unknown>)[part];
      return sub(target, value);
    }
    case 'type':
      return (Array.isArray(arg) ? (arg as string[]) : [arg as string]).some((t) => isType(value, t));
    case 'enum':
      return (arg as unknown[]).some((e) => deepEqual(e, value));
    case 'const':
      return deepEqual(arg, value);
    case 'minLength':
      return typeof value !== 'string' || [...value].length >= (arg as number);
    case 'maxLength':
      return typeof value !== 'string' || [...value].length <= (arg as number);
    case 'pattern':
      return typeof value !== 'string' || new RegExp(arg as string, 'u').test(value);
    case 'minimum':
      return typeof value !== 'number' || value >= (arg as number);
    case 'maximum':
      return typeof value !== 'number' || value <= (arg as number);
    case 'required':
      return obj === undefined || (arg as string[]).every((k) => k in obj);
    case 'properties':
      return obj === undefined || Object.entries(arg as Record<string, unknown>).every(([k, s]) => !(k in obj) || sub(s, obj[k]));
    case 'minItems':
      return list === undefined || list.length >= (arg as number);
    case 'maxItems':
      return list === undefined || list.length <= (arg as number);
    case 'uniqueItems':
      return list === undefined || arg !== true || new Set(list.map((x) => JSON.stringify(x))).size === list.length;
    case 'items':
      return list === undefined || list.every((x) => sub(arg, x));
    case 'contains':
      return list === undefined || list.some((x) => sub(arg, x));
    case 'allOf':
      return (arg as unknown[]).every((s) => sub(s, value));
    case 'oneOf':
      return (arg as unknown[]).filter((s) => sub(s, value)).length === 1;
    case 'if':
      if (sub(arg, value)) return schema['then'] === undefined || sub(schema['then'], value);
      return schema['else'] === undefined || sub(schema['else'], value);
    case 'then':
    case 'else':
      return true; // evaluated with `if`
    default:
      throw new Error(`json-schema checker: unsupported keyword "${keyword}"`);
  }
}

/** The JSON a decoded strict-JSON value stands for (Maps become objects; a float literal becomes a number). */
export function toPlain(value: unknown, isFloat: (v: unknown) => number | undefined): unknown {
  const f = isFloat(value);
  if (f !== undefined) return f;
  if (Array.isArray(value)) return value.map((x) => toPlain(x, isFloat));
  if (value instanceof Map) return Object.fromEntries([...value].map(([k, v]) => [k, toPlain(v, isFloat)]));
  return value;
}

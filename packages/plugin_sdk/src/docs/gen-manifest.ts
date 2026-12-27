// The manifest reference page (`reference/manifest.md`), generated from the manifest JSON schema
// (`packages/plugin_sdk/schema/manifest.schema.json`), which the SDK owns. One table per object: field, type,
// whether it is required, its constraints and its description. Types, required lists, limits and descriptions all
// come from the schema; a test runs the shared manifest vectors through the schema and checks its limits against
// `policy/limits.json`, so the page cannot disagree with the validator.
//
// The generator stops when a member has no description, when the schema uses a keyword it does not know how to
// show, or when a `$ref` does not resolve, so a new rule cannot ship undocumented.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { formatApiVersion, HOST_API } from '../manifest/versions.js';
import { type Generator, GenError, code, frontMatter, generatedNotice, page, table } from './gen-core.js';
import { SDK_DIR } from './gen-limits.js';
import type { Layout } from './paths.js';

const PAGE = 'reference/manifest.md';
const SCRIPT = 'docs:gen:manifest';
const SCHEMA_SOURCE = 'packages/plugin_sdk/schema/manifest.schema.json';

type Node = { readonly [key: string]: unknown };

/** The keywords this page knows how to show (or that need no showing). Any other keyword stops generation. */
const KNOWN = new Set([
  '$schema', '$id', '$ref', '$defs', 'title', 'description', 'type', 'required', 'properties', 'enum', 'const',
  'minLength', 'maxLength', 'pattern', 'minimum', 'maximum', 'minItems', 'maxItems', 'uniqueItems', 'items',
  'oneOf', 'allOf', 'if', 'then', 'else', 'contains',
]);

export function loadManifestSchema(layout: Layout): Node {
  const file = join(layout.repoRoot, SDK_DIR, 'schema', 'manifest.schema.json');
  if (!existsSync(file)) throw new GenError(`${SCHEMA_SOURCE} not found`);
  return JSON.parse(readFileSync(file, 'utf8')) as Node;
}

class Gen {
  constructor(private readonly root: Node) {}

  /** Follows a local `$ref`; the node keeps its own keywords (a description beside the `$ref` wins). */
  resolve(node: Node): Node {
    const ref = node['$ref'];
    if (typeof ref !== 'string') return node;
    let target: unknown = this.root;
    for (const part of ref.replace(/^#\//, '').split('/')) target = (target as Node | undefined)?.[part];
    if (typeof target !== 'object' || target === null) throw new GenError(`$ref "${ref}" does not resolve`);
    const own = Object.fromEntries(Object.entries(node).filter(([key]) => key !== '$ref'));
    return { ...(target as Node), ...own };
  }

  checkKeywords(node: Node, where: string): void {
    for (const key of Object.keys(node)) {
      if (!KNOWN.has(key)) throw new GenError(`${where}: schema keyword "${key}" is not supported by the generator`);
    }
  }

  describe(node: Node, where: string): string {
    const text = node['description'];
    if (typeof text !== 'string' || text.trim() === '') throw new GenError(`${where} has no description in the schema`);
    return text;
  }

  /** `string`, `array of string`, `object (setting)` and so on. */
  typeText(node: Node, where: string): string {
    const resolved = this.resolve(node);
    const branches = resolved['oneOf'];
    if (Array.isArray(branches)) return branches.map((b) => this.typeText(b as Node, where)).join(' or ');
    const type = resolved['type'];
    const names = Array.isArray(type) ? (type as string[]) : typeof type === 'string' ? [type] : [];
    if (names.length === 0 && Array.isArray(resolved['enum'])) return 'string';
    if (names.length === 0) return 'any';
    if (names.length >= 5 && !names.includes('null')) return 'any value';
    return names
      .map((t) => {
        if (t === 'array') return `array of ${this.itemType(resolved)}`;
        return t;
      })
      .join(' or ');
  }

  private itemType(array: Node): string {
    const items = array['items'];
    if (typeof items !== 'object' || items === null) return 'any';
    const item = this.resolve(items as Node);
    if (item['type'] === 'object') return 'object';
    return this.typeText(item, 'items');
  }

  /** The limits and shape rules of one member, in the order of the keywords below. */
  constraints(node: Node): string[] {
    const n = this.resolve(node);
    const out: string[] = [];
    const min = n['minLength'];
    const max = n['maxLength'];
    if (typeof min === 'number' && typeof max === 'number') out.push(`${min} to ${max} characters`);
    else if (typeof max === 'number') out.push(`at most ${max} characters`);
    else if (typeof min === 'number') out.push(`at least ${min} characters`);
    if (typeof n['minimum'] === 'number' && typeof n['maximum'] === 'number') out.push(`${n['minimum']} to ${n['maximum']}`);
    const minItems = n['minItems'];
    const maxItems = n['maxItems'];
    if (typeof minItems === 'number' && typeof maxItems === 'number') out.push(`${minItems} to ${maxItems} items`);
    else if (typeof maxItems === 'number') out.push(`at most ${maxItems} items`);
    else if (typeof minItems === 'number') out.push(`at least ${minItems} ${minItems === 1 ? 'item' : 'items'}`);
    if (n['uniqueItems'] === true) out.push('items are unique');
    if (Array.isArray(n['enum'])) out.push(`one of ${(n['enum'] as string[]).map((v) => code(v)).join(', ')}`);
    if ('const' in n) out.push(`must be ${code(JSON.stringify(n['const']))}`);
    if (typeof n['pattern'] === 'string') out.push(`matches ${code(n['pattern'])}`);
    const items = n['items'];
    if (typeof items === 'object' && items !== null) {
      const item = this.resolve(items as Node);
      if (Array.isArray(item['enum'])) out.push(`each item is one of ${(item['enum'] as string[]).map((v) => code(v)).join(', ')}`);
    }
    return out;
  }

  /** The member names of an object schema with a `properties` map, in schema order. */
  members(node: Node): [string, Node][] {
    const props = this.resolve(node)['properties'];
    return typeof props === 'object' && props !== null ? Object.entries(props as Record<string, Node>) : [];
  }

  /** Rules of the form "when `type` is X, this member must look like Y" from the object's `allOf`. */
  conditional(object: Node, member: string): { when: string; constraints: string[]; required: boolean; type: string | undefined }[] {
    const out: { when: string; constraints: string[]; required: boolean; type: string | undefined }[] = [];
    const rules = this.resolve(object)['allOf'];
    if (!Array.isArray(rules)) return out;
    for (const rule of rules as Node[]) {
      const cond = (rule['if'] as Node | undefined)?.['properties'] as Record<string, Node> | undefined;
      const then = rule['then'] as Node | undefined;
      if (cond === undefined || then === undefined) continue;
      const [field, test] = Object.entries(cond)[0] ?? [];
      if (field === undefined || test === undefined || !('const' in test)) continue;
      const shape = (then['properties'] as Record<string, Node> | undefined)?.[member];
      const required = ((then['required'] as string[] | undefined) ?? []).includes(member);
      if (shape === undefined && !required) continue;
      out.push({
        when: `${code(field)} is ${code(String(test['const']))}`,
        constraints: shape === undefined ? [] : this.constraintsDeep(shape),
        required,
        type: shape === undefined ? undefined : this.typeText(shape, member),
      });
    }
    return out;
  }

  private constraintsDeep(node: Node): string[] {
    const out = this.constraints(node);
    const items = node['items'];
    if (typeof items === 'object' && items !== null) {
      const item = this.resolve(items as Node);
      if (item['type'] === 'object') out.push('each item is described under its own heading');
    }
    return out;
  }

  rows(object: Node, path: string): string[][] {
    const required = new Set((this.resolve(object)['required'] as string[] | undefined) ?? []);
    return this.members(object).map(([name, node]) => {
      const where = `${path}${name}`;
      this.checkKeywords(node, where);
      const text = this.describe(this.resolve(node), where);
      const cond = this.conditional(object, name);
      const constraints = this.constraints(node);
      for (const c of cond) {
        if (c.constraints.length > 0) constraints.push(`when ${c.when}: ${c.constraints.join('; ')}`);
      }
      const when = cond.filter((c) => c.required).map((c) => c.when);
      let needed = required.has(name) ? 'yes' : 'no';
      if (needed === 'no' && when.length > 0) needed = `when ${when.join(' or ')}`;
      let typeText = this.typeText(node, where);
      if (typeText === 'any') typeText = cond.map((c) => c.type).find((t) => t !== undefined) ?? 'any';
      const nullable = typeText.split(' or ').includes('null');
      return [
        code(`${path}${name}`),
        typeText.replace(/ or null$/, '').replace(/^null or /, ''),
        needed,
        [...constraints, ...(nullable ? ['`null` counts as absent'] : [])].join('; ') || 'none',
        text,
      ];
    });
  }

  /** The objects to show, each once, in reading order: the schema root, then the objects its members hold. */
  sections(): { heading: string; intro: string; node: Node; path: string }[] {
    const seen = new Set<Node>();
    const out: { heading: string; intro: string; node: Node; path: string }[] = [];
    const visit = (heading: string, node: Node, path: string, intro: string): void => {
      const resolved = this.resolve(node);
      if (seen.has(resolved)) return;
      seen.add(resolved);
      out.push({ heading, intro, node: resolved, path });
      for (const [name, member] of this.members(resolved)) {
        const target = this.memberObject(member);
        if (target !== undefined) visit(name, target.node, `${path}${name}${target.list ? '[]' : ''}.`, target.intro(name));
      }
      // Objects that appear only inside a conditional rule (the `options` of an `enum` setting).
      const rules = resolved['allOf'];
      if (Array.isArray(rules)) {
        for (const rule of rules as Node[]) {
          const props = (rule['then'] as Node | undefined)?.['properties'] as Record<string, Node> | undefined;
          for (const [name, member] of Object.entries(props ?? {})) {
            const own = this.members(resolved).find(([ownName]) => ownName === name);
            if (own !== undefined && this.memberObject(own[1]) !== undefined) continue;
            const target = this.memberObject(member);
            if (target !== undefined) visit(name, target.node, `${path}${name}${target.list ? '[]' : ''}.`, target.intro(name));
          }
        }
      }
    };
    visit('Top-level members', this.root, '', 'The members of `manifest.json` itself.');
    return out;
  }

  private memberObject(member: Node): { node: Node; list: boolean; intro: (name: string) => string } | undefined {
    const resolved = this.resolve(member);
    const branches = resolved['oneOf'];
    const direct = Array.isArray(branches)
      ? (branches as Node[]).map((b) => this.resolve(b)).find((b) => b['type'] === 'object')
      : resolved;
    const items = resolved['items'];
    const target =
      direct !== undefined && direct['type'] === 'object'
        ? direct
        : typeof items === 'object' && items !== null && this.resolve(items as Node)['type'] === 'object'
          ? this.resolve(items as Node)
          : undefined;
    if (target === undefined) return undefined;
    const asList = target !== direct;
    return {
      node: target,
      list: asList,
      intro: (name) => (asList ? `Each item of ${code(name)} is an object with these members. The table names each field with its path.` : `The object ${code(name)} has these members.`),
    };
  }

  rules(): string[] {
    const out: string[] = [];
    const rules = this.root['allOf'];
    if (!Array.isArray(rules)) return out;
    (rules as Node[]).forEach((rule, i) => out.push(this.describe(rule, `allOf[${i}]`)));
    return out;
  }
}

/** The path of every manifest field the schema describes (`permissions.network`, `settings[].key`), in page order. */
export function manifestFieldPaths(layout: Layout): string[] {
  const gen = new Gen(loadManifestSchema(layout));
  return gen.sections().flatMap((section) => gen.members(section.node).map(([name]) => `${section.path}${name}`));
}

export function generateManifestPage(layout: Layout): string {
  const root = loadManifestSchema(layout);
  const gen = new Gen(root);
  gen.checkKeywords(root, 'schema');
  const blocks: string[] = [
    frontMatter('Manifest reference', formatApiVersion(HOST_API)),
    '# Manifest reference',
    generatedNotice(SCHEMA_SOURCE, SCRIPT),
    `${gen.describe(root, 'schema')} This page lists every member of the manifest, one table for each object. Limits come from \`policy/limits.json\`, the file that the app and this SDK share. \`golpo-plugin validate\` applies the same rules and reports each failure with an error code from the [error reference](errors.md).`,
    'The schema is `schema/manifest.schema.json` in the SDK package. It is JSON Schema 2020-12. A shared test runs the manifest test vectors through it and through the validator, so the two cannot differ except in the rules listed under "Rules the schema cannot check".',
  ];
  for (const section of gen.sections()) {
    const heading = section.path === '' ? section.heading : section.path.replace(/\.$/, '');
    blocks.push(`## ${section.path === '' ? heading : code(heading)}`);
    blocks.push(section.intro);
    blocks.push(table(['Field', 'Type', 'Required', 'Limits and rules', 'Description'], gen.rows(section.node, section.path)));
  }
  const rules = gen.rules();
  if (rules.length > 0) {
    blocks.push('## Rules across members', 'These rules look at more than one member of the manifest.', rules.map((r) => `- ${r}`).join('\n'));
  }
  blocks.push(
    '## Rules the schema cannot check',
    'The validator enforces these rules, and a schema cannot express them. The shared test vectors cover each one.',
    [
      '- The grammar of a `permissions.network` entry: public suffixes, IP addresses, schemes, ports, escapes and duplicates after normalisation. See [Limits, permissions and trust levels](limits.md).',
      '- That the entry `*` of `permissions.network` needs `apiVersion` `1.3` or later.',
      '- That each `permissions.signIn` entry is one exact host, that a `permissions.network` entry matches it, and that no entry repeats.',
      '- That setting keys are unique, that option values are unique within a setting, and that the default of an `enum` setting is one of its option values.',
      '- That each number of `version` fits in a signed 64-bit integer.',
      '- That an `integer` default is written without a fraction or exponent.',
      '- The strict reading of the file: size, UTF-8 without a byte order mark, no duplicate keys and bounded depth.',
      '- The hash of each file: the package check compares it, the manifest check does not.',
    ].join('\n'),
  );
  return page(blocks);
}

export const manifestGenerator: Generator = {
  script: SCRIPT,
  page: PAGE,
  generate: generateManifestPage,
};

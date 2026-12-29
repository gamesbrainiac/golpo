// Drift guard (REF-103, extended by REF-104 for types/entry-points.d.ts and src/plugin/define-plugin.ts):
// types/host.d.ts and types/contracts.d.ts against the host API document
// (packages/golpo_plugin_host/doc/host-api-v1.md). The document is checked against the app's code by
// tool/check_api_doc.dart (the member table against host_api.dart, the error lists against the code),
// so a type that agrees with the document agrees with the app. Fails when a member is added,
// removed, renamed or granted differently on one side only, or when an error code, an error reason, a
// fetch method, a content key scheme or a text format differs.
import { existsSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import ts from 'typescript';
import { CAPABILITY_ENTRY_POINTS } from '../src/plugin/define-plugin.js';
import { describe, expect, it } from 'vitest';

const sdkDir = join(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = join(sdkDir, '..', '..');
const docPath = join(repoRoot, 'packages', 'golpo_plugin_host', 'doc', 'host-api-v1.md');
const inRepo = existsSync(join(repoRoot, 'openspec'));

// ---- the types -----------------------------------------------------------------

const program = ts.createProgram({
  rootNames: [join(sdkDir, 'types', 'index.d.ts')],
  options: {
    target: ts.ScriptTarget.ES2022,
    lib: ['lib.es2022.d.ts'],
    module: ts.ModuleKind.ESNext,
    moduleResolution: ts.ModuleResolutionKind.Bundler,
    types: [],
    strict: true,
    noEmit: true,
    skipLibCheck: false,
  },
});
const checker = program.getTypeChecker();

function declaredType(file: string, name: string): ts.Type {
  const source = program.getSourceFile(join(sdkDir, 'types', file));
  if (source === undefined) throw new Error(`types/${file} is not part of the program`);
  for (const statement of source.statements) {
    if (
      (ts.isInterfaceDeclaration(statement) || ts.isTypeAliasDeclaration(statement)) &&
      statement.name.text === name
    ) {
      return checker.getTypeAtLocation(statement);
    }
  }
  throw new Error(`types/${file} declares no ${name}`);
}

function literals(type: ts.Type): string[] {
  const parts = type.isUnion() ? type.types : [type];
  return parts.map((t) => {
    if (!t.isStringLiteral()) throw new Error(`not a string literal union: ${checker.typeToString(type)}`);
    return t.value;
  });
}

/** Every leaf member of a type as `a.b`: a function, a constructor or a plain value is a leaf, any other object is expanded. */
function leaves(type: ts.Type, prefix: string, out: string[]): void {
  for (const property of type.getProperties()) {
    const propertyType = checker.getTypeOfSymbol(property);
    const name = prefix === '' ? property.name : `${prefix}.${property.name}`;
    const isLeaf =
      (propertyType.flags & ts.TypeFlags.Object) === 0 ||
      propertyType.getCallSignatures().length > 0 ||
      propertyType.getConstructSignatures().length > 0;
    if (isLeaf) out.push(name);
    else leaves(propertyType, name, out);
  }
}

type Grant = 'always' | 'network' | 'secureStorage' | 'account';

/** Every member of `host` and what grants it, read from the interfaces host.d.ts composes `Host<G>` from. */
function typeMembers(): Map<string, Grant> {
  const sources: [string, Grant][] = [
    ['HostBase', 'always'],
    ['HostWithFetch', 'network'],
    ['HostWithSecureStorage', 'secureStorage'],
    ['HostWithAccount', 'account'],
  ];
  const members = new Map<string, Grant>();
  for (const [name, grant] of sources) {
    const found: string[] = [];
    leaves(declaredType('host.d.ts', name), '', found);
    for (const member of found) {
      expect(members.has(member), `${member} is declared twice`).toBe(false);
      members.set(member, grant);
    }
  }
  return members;
}

// ---- the document -----------------------------------------------------------------

function section(doc: string, heading: string): string {
  const lines = doc.split('\n');
  const start = lines.findIndex((l) => l.startsWith(heading));
  if (start < 0) throw new Error(`the API document has no "${heading}"`);
  const level = /^#+/.exec(heading)?.[0].length ?? 1;
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    const m = /^(#+) /.exec(lines[i] ?? '');
    if (m !== null && (m[1]?.length ?? 99) <= level) {
      end = i;
      break;
    }
  }
  return lines.slice(start + 1, end).join('\n');
}

function tableRows(text: string): string[][] {
  const rows: string[][] = [];
  for (const line of text.split('\n')) {
    if (!line.startsWith('|')) continue;
    const cells = line
      .slice(1, line.lastIndexOf('|'))
      .split('|')
      .map((c) => c.trim());
    if (cells.every((c) => /^-+$/.test(c))) continue;
    rows.push(cells);
  }
  return rows.slice(1); // the header row
}

const ticks = (text: string): string[] => [...text.matchAll(/`([^`]+)`/g)].map((m) => m[1] ?? '');

function documentMembers(doc: string): Map<string, Grant> {
  const members = new Map<string, Grant>();
  for (const [member, , , granted] of tableRows(section(doc, '### 3.1 Member table'))) {
    const when = granted ?? '';
    const grant: Grant = when.startsWith('Always')
      ? 'always'
      : when.includes('permissions.network')
        ? 'network'
        : when.includes('permissions.secureStorage')
          ? 'secureStorage'
          : when.includes('`account`')
            ? 'account'
            : (() => {
                throw new Error(`unknown grant "${when}" in the member table`);
              })();
    for (const name of ticks(member ?? '')) {
      if (!name.startsWith('host.')) throw new Error(`unexpected member "${name}"`);
      members.set(name.slice('host.'.length), grant);
    }
  }
  return members;
}

function documentCodes(doc: string): string[] {
  return tableRows(section(doc, '### 5.2 Codes a plugin may use')).flatMap((r) => ticks(r[0] ?? ''));
}

function documentReasons(doc: string): Map<string, string[]> {
  const reasons = new Map<string, Set<string>>();
  const add = (code: string, reason: string): void => {
    const set = reasons.get(code) ?? new Set<string>();
    set.add(reason);
    reasons.set(code, set);
  };
  for (const [code, kept] of tableRows(section(doc, '### 5.3 Reasons a plugin may use'))) {
    for (const c of ticks(code ?? '')) {
      for (const r of ticks(kept ?? '')) add(c, r);
      add(c, '');
    }
  }
  const host = section(doc, '### 5.4 Reasons the host produces');
  const parts = host.split(/^\*\*`([a-z-]+)`\*\*/m);
  // parts: [before, code, body, code, body, ...]
  for (let i = 1; i < parts.length; i += 2) {
    const code = parts[i] ?? '';
    const body = parts[i + 1] ?? '';
    const rows = tableRows(body);
    if (rows.length > 0) {
      for (const row of rows) for (const r of ticks(row[0] ?? '')) add(code, r);
    } else {
      // `not-entitled`: the reason `not-found` can come from the plugin.
      for (const r of ticks(body.split('\n\n')[0] ?? '')) if (r !== code) add(code, r);
    }
  }
  const out = new Map<string, string[]>();
  for (const [code, set] of reasons) out.set(code, [...set].filter((r) => r !== '').sort());
  return out;
}

const sorted = (values: readonly string[]): string[] => [...values].sort();

const suite = inRepo ? describe : describe.skip;

suite('host.d.ts against host-api-v1.md', () => {
  it('finds the document in the repository', () => {
    expect(existsSync(docPath), docPath).toBe(true);
  });

  const doc = (): string => readFileSync(docPath, 'utf8');

  it('has exactly the members of the member table, each granted as the table says', () => {
    const fromTypes = typeMembers();
    // host-api-v1.md describes API 1.0; `settings.secret` is the one member API 1.1 added (task 1.6 of add-librivox-debrid).
    fromTypes.delete('settings.secret');
    const fromDoc = documentMembers(doc());
    expect(fromDoc.size, 'the member table was read').toBeGreaterThan(10);
    expect(sorted([...fromTypes.keys()])).toEqual(sorted([...fromDoc.keys()]));
    for (const [member, grant] of fromDoc) {
      expect(fromTypes.get(member), `${member} is granted by`).toBe(grant);
    }
  });

  it('has exactly the error codes of section 5.2', () => {
    const codes = literals(declaredType('host.d.ts', 'PluginErrorCode'));
    expect(sorted(codes)).toEqual(sorted(documentCodes(doc())));
    expect(codes.length).toBe(5);
  });

  it('has exactly the reasons of sections 5.3 and 5.4 for each code', () => {
    const fromDoc = documentReasons(doc());
    const reasons = declaredType('host.d.ts', 'PluginErrorReasons');
    const fromTypes = new Map<string, string[]>();
    for (const property of reasons.getProperties()) {
      fromTypes.set(property.name, sorted(literals(checker.getTypeOfSymbol(property))));
    }
    expect(sorted([...fromTypes.keys()])).toEqual(sorted(documentCodes(doc())));
    for (const [code, expected] of fromDoc) {
      expect(fromTypes.get(code), `reasons of ${code}`).toEqual(expected);
    }
    expect(sorted([...fromDoc.keys()])).toEqual(sorted([...fromTypes.keys()]));
  });

  it('has the fetch methods, the content key schemes and the text formats of the document', () => {
    const text = doc();
    const fetchSection = section(text, '### 3.4 `host.fetch(url, options)`');
    const allowed = /Allowed methods[\s\S]*?`CONNECT`/.exec(fetchSection)?.[0] ?? '';
    const methods = ticks(allowed).filter((m) => m !== 'CONNECT');
    expect(methods.length).toBe(7);
    expect(sorted(literals(declaredType('host.d.ts', 'FetchMethod')))).toEqual(sorted(methods));

    const responseTypes = /`responseType`: `text` \(the default\), `json` or `bytes`/.test(fetchSection);
    expect(responseTypes, 'the document lists the response types').toBe(true);
    expect(sorted(literals(declaredType('host.d.ts', 'FetchResponseType')))).toEqual(['bytes', 'json', 'text']);

    const keys = section(text, '### 4.8 Download descriptor');
    const schemes = tableRows(keys.slice(keys.indexOf('Supported schemes'))).flatMap((r) => ticks(r[0] ?? ''));
    expect(schemes.length).toBe(3);
    expect(sorted(literals(declaredType('contracts.d.ts', 'ContentKeyScheme')))).toEqual(sorted(schemes));

    const formats = /`format`, one of\s+`epub`, `mobi` or `txt`/.test(section(text, '## 2. Capabilities and entry points'));
    expect(formats, 'the document lists the text formats').toBe(true);
    expect(sorted(literals(declaredType('contracts.d.ts', 'TextFormat')))).toEqual(['epub', 'mobi', 'txt']);
  });

  it('has exactly the entry points and arguments of section 2, with the capability table of the document', () => {
    const text = section(doc(), '## 2. Capabilities and entry points');

    // Entry points and their argument names: the `### name(args)` headings.
    const fromDoc = new Map<string, string[]>();
    for (const m of text.matchAll(/^### `(\w+)\(([^)]*)\)`$/gm)) {
      fromDoc.set(m[1] ?? '', (m[2] ?? '').split(',').map((a) => a.trim()).filter((a) => a !== ''));
    }
    expect(fromDoc.size, 'the entry point headings were read').toBe(12);
    const fromTypes = new Map<string, string[]>();
    for (const property of declaredType('entry-points.d.ts', 'EntryPoints').getProperties()) {
      const signatures = checker.getTypeOfSymbol(property).getCallSignatures();
      expect(signatures.length, `${property.name} has one signature`).toBe(1);
      fromTypes.set(property.name, (signatures[0]?.getParameters() ?? []).map((p) => p.name));
    }
    expect(sorted([...fromTypes.keys()])).toEqual(sorted([...fromDoc.keys()]));
    for (const [name, args] of fromDoc) expect(fromTypes.get(name), `arguments of ${name}`).toEqual(args);

    // The capability table: types, the run-time table and the document agree, in the document's order.
    const table = new Map<string, string[]>();
    for (const [capability, entryPoints] of tableRows(text.split(/^### /m)[0] ?? '')) table.set(ticks(capability ?? '')[0] ?? '', ticks(entryPoints ?? ''));
    expect(table.size, 'the capability table was read').toBe(6);
    const typed = new Map<string, string[]>();
    for (const property of declaredType('entry-points.d.ts', 'CapabilityEntryPoints').getProperties()) {
      typed.set(property.name, literals(checker.getTypeOfSymbol(property)));
    }
    expect(sorted([...typed.keys()])).toEqual(sorted([...table.keys()]));
    for (const [capability, names] of table) {
      expect(sorted(typed.get(capability) ?? []), `types: ${capability}`).toEqual(sorted(names));
      expect([...(CAPABILITY_ENTRY_POINTS[capability] ?? [])], `run time: ${capability}`).toEqual(names);
    }
    expect(sorted(Object.keys(CAPABILITY_ENTRY_POINTS))).toEqual(sorted([...table.keys()]));
    // Every entry point belongs to exactly one capability, and API 1.0 has no optional entry point.
    expect(sorted([...table.values()].flat())).toEqual(sorted([...fromDoc.keys()]));
    const optional = declaredType('entry-points.d.ts', 'CapabilityOptionalEntryPoints');
    for (const property of optional.getProperties()) {
      expect(checker.typeToString(checker.getTypeOfSymbol(property)), `optional entry points of ${property.name}`).toBe('never');
    }
  });

  it('has the text shapes of sections 4.9 and 4.10: field names, which are required, and the limits in the comments (TXT-402)', () => {
    const text = doc();
    const s49 = section(text, '### 4.9 Text search page and text items');
    const s410 = section(text, '### 4.10 Text download descriptor');
    const tables = (body: string): string[][][] =>
      body
        .split(/\n\n/)
        .filter((block) => block.trimStart().startsWith('|'))
        .map((block) => tableRows(block));
    const [itemRows, formatRows] = tables(s49);
    const [descriptorRows, fileRows] = tables(s410);
    expect([itemRows, formatRows, descriptorRows, fileRows].every((rows) => (rows?.length ?? 0) > 0), 'the four tables were read').toBe(true);

    // [type name, document rows, members the types add on purpose (the document says they must be null or absent)]
    const cases: [string, string[][] | undefined, string[]][] = [
      ['TextItem', itemRows, ['availability', 'price']],
      ['TextFormatOffer', formatRows, []],
      ['TextDownloadDescriptor', descriptorRows, ['contentKey']],
      ['TextDownloadFile', fileRows, []],
    ];
    for (const [name, rows, extras] of cases) {
      const fromDoc = new Map<string, boolean>();
      for (const row of rows ?? []) fromDoc.set(ticks(row[0] ?? '')[0] ?? '', (row[2] ?? '').trim() === 'Yes');
      const type = declaredType('contracts.d.ts', name);
      const fromTypes = new Map<string, boolean>();
      for (const property of type.getProperties()) {
        fromTypes.set(property.name, (property.flags & ts.SymbolFlags.Optional) === 0);
      }
      for (const extra of extras) fromTypes.delete(extra);
      for (const extra of extras) fromDoc.delete(extra);
      expect(sorted([...fromTypes.keys()]), `fields of ${name}`).toEqual(sorted([...fromDoc.keys()]));
      for (const [field, required] of fromDoc) expect(fromTypes.get(field), `${name}.${field} required`).toBe(required);
    }

    // The page and the limits: the comments in the types name the numbers of the document.
    const types = readFileSync(join(sdkDir, 'types', 'contracts.d.ts'), 'utf8');
    for (const limit of ['at most 100 characters', 'At most 100 items', '104857600', 'at most 16 entries']) {
      expect(types.includes(limit) || types.toLowerCase().includes(limit.toLowerCase()), `contracts.d.ts mentions "${limit}"`).toBe(true);
    }
    for (const limit of ['`maxTextSearchItems`', '`maxTextFormatEntries`', '`textFormatLabelMaxLength`', '`maxTextDownloadBytes`']) {
      expect(text.includes(limit), `the document names ${limit}`).toBe(true);
    }
    expect(sorted(declaredType('contracts.d.ts', 'TextSearchPage').getProperties().map((p) => p.name))).toEqual(['items', 'nextPage']);
  });

  it('keeps the API minor registry to the minors the document describes (1.1 adds only host.settings.secret, 1.2 only the preparing option, 1.3 only a manifest entry)', () => {
    expect(sorted(literals(declaredType('host.d.ts', 'ApiVersion')))).toEqual(['1.0', '1.1', '1.2', '1.3', '1.4']);
    expect(declaredType('host.d.ts', 'PluginErrorRetryOptions').getProperties().map((p) => p.name)).toContain('preparing');
    for (const name of ['HostMembersSince', 'OptionalEntryPointsSince']) {
      const file = name === 'HostMembersSince' ? 'host.d.ts' : 'entry-points.d.ts';
      const type = declaredType(file, name);
      expect(sorted(type.getProperties().map((p) => p.name)), name).toEqual(['1.0']);
      expect(checker.getTypeOfSymbol(type.getProperties()[0] as ts.Symbol).getProperties(), `${name} adds nothing in 1.0`).toEqual([]);
    }
  });
});

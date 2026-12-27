// The limits, permissions and trust levels page (`reference/limits.md`).
//
// Part 1, the limits, is built from `policy/limits.json` (names, values, groups) and `limit-descriptions.ts` (the
// meaning of each limit). Every value on the page is computed from the JSON, with its unit in readable form. The
// generator stops when a limit has no description, a description names a limit the file lacks, or a group has no
// section, so a new limit cannot ship undocumented.
//
// Part 2, the permissions, is built from the types (`PluginDeclaration`, `HostGrants`, the `NotGranted` messages and
// the doc comments of `host.d.ts`) and from the shared vectors, so the examples of accepted and refused entries are
// real cases that the app runs too. The field-by-field manifest reference is
// `reference/manifest.md`.
//
// Part 3, the trust levels, is built from the package vectors (how each kind of signature ends up) and the
// hand-maintained fragment `src/docs/fragments/trust-levels.md` (what the user sees). A test compares the level names with
// the app's code.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import type ts from 'typescript';
import { type Generator, GenError, anchor, code, frontMatter, generatedNotice, page, table } from './gen-core.js';
import { readCapabilityMap } from './gen-entry-points.js';
import { SDK_DIR } from './gen-limits.js';
import {
  type Doc,
  type TypeProgram,
  apiVersionOf,
  docOfSymbol,
  findDeclaration,
  firstParagraph,
  interfaceFields,
  loadTypeProgram,
  sourceFileOf,
} from './gen-ts.js';
import { GROUPS, type Entry, type Unit } from './limit-descriptions.js';
import type { Layout } from './paths.js';

const PAGE = 'reference/limits.md';
const SCRIPT = 'docs:gen:limits';
const NOTICE_SOURCE = 'packages/plugin_sdk/policy/limits.json';
const HOST_SOURCE = 'packages/plugin_sdk/types/host.d.ts';
const ENTRY_POINTS_SOURCE = 'packages/plugin_sdk/types/entry-points.d.ts';
const TRUST_FRAGMENT = 'trust-levels.md';
const CONSENT_FRAGMENT = 'consent-text.md';

// ---------------------------------------------------------------------------
// The limits file and the descriptions.

/** One limit of the file with what the page needs to render it. */
export interface LimitRow {
  readonly group: string;
  readonly name: string;
  /** A number, or for `pluginCallDeadlinesMs` the milliseconds by entry point. */
  readonly value: number | Readonly<Record<string, number>>;
  readonly unit: Unit;
  readonly description: string;
  /** The heading of the limit and so the anchor other pages link to. */
  readonly heading: string;
  readonly anchor: string;
}

export interface LimitsDocument {
  /** In the order of the file: groups, then limits within a group. */
  readonly groups: readonly { readonly key: string; readonly title: string; readonly intro: string; readonly rows: readonly LimitRow[] }[];
  readonly rows: readonly LimitRow[];
}

/** The unit a limit name says, or the unit its description entry gives first. */
export function unitOf(name: string, entry: Entry): Unit {
  if (typeof entry !== 'string') return entry[0];
  if (/Ms$/.test(name)) return 'milliseconds';
  if (/Seconds$/.test(name)) return 'seconds';
  if (/Bytes$/.test(name)) return 'bytes';
  if (/Chars$|Length$/.test(name)) return 'characters';
  return 'count';
}

const descriptionOf = (entry: Entry): string => (typeof entry === 'string' ? entry : entry[1]);

/** Names that two groups share: they are told apart by their group in the heading. */
function duplicateNames(groups: Record<string, Record<string, unknown>>): Set<string> {
  const seen = new Set<string>();
  const duplicates = new Set<string>();
  for (const group of Object.values(groups)) {
    for (const name of Object.keys(group)) (seen.has(name) ? duplicates : seen).add(name);
  }
  return duplicates;
}

/** The heading text of a limit, without the Markdown code marks. */
function headingOf(name: string, group: string, duplicates: ReadonlySet<string>): string {
  return duplicates.has(name) ? `${name} (${group})` : name;
}

/** The anchor of a limit on the limits page: `idmaxlength-manifest` for a name two groups share, else the lower-case name. */
export function limitAnchor(name: string, group?: string): string {
  return anchor(group === undefined ? name : `${name} (${group})`);
}

function readLimitsFile(layout: Layout): Record<string, Record<string, unknown>> {
  const file = join(layout.repoRoot, SDK_DIR, 'policy', 'limits.json');
  if (!existsSync(file)) throw new GenError(`${join(SDK_DIR, 'policy', 'limits.json')} not found`);
  const parsed = JSON.parse(readFileSync(file, 'utf8')) as { format?: unknown; limits?: unknown };
  if (parsed.format !== 1) throw new GenError(`policy/limits.json has format ${JSON.stringify(parsed.format)}; this generator reads format 1`);
  if (typeof parsed.limits !== 'object' || parsed.limits === null) throw new GenError('policy/limits.json has no "limits"');
  return parsed.limits as Record<string, Record<string, unknown>>;
}

/** Loads `limits.json` and checks it against the descriptions: both directions, every group. */
export function loadLimitsDocument(layout: Layout): LimitsDocument {
  const file = readLimitsFile(layout);
  const duplicates = duplicateNames(file);
  const problems: string[] = [];
  for (const group of Object.keys(file)) {
    if (!(group in GROUPS)) problems.push(`group "${group}" of policy/limits.json has no section in src/docs/limit-descriptions.ts`);
  }
  for (const group of Object.keys(GROUPS)) {
    if (!(group in file)) problems.push(`src/docs/limit-descriptions.ts describes group "${group}", which policy/limits.json lacks`);
  }
  const groups = Object.entries(file).flatMap(([key, limits]) => {
    const described = GROUPS[key];
    if (described === undefined) return [];
    for (const name of Object.keys(limits)) {
      if (!(name in described.limits)) problems.push(`limit ${key}.${name} has no description in src/docs/limit-descriptions.ts`);
    }
    for (const name of Object.keys(described.limits)) {
      if (!(name in limits)) problems.push(`src/docs/limit-descriptions.ts describes ${key}.${name}, which policy/limits.json lacks`);
    }
    const rows = Object.entries(limits).flatMap(([name, value]): LimitRow[] => {
      const entry = described.limits[name];
      if (entry === undefined) return [];
      const valid =
        typeof value === 'number' && Number.isSafeInteger(value) && value >= 0
          ? true
          : name === 'pluginCallDeadlinesMs' &&
            typeof value === 'object' &&
            value !== null &&
            Object.values(value).every((item) => typeof item === 'number' && Number.isSafeInteger(item) && item >= 0);
      if (!valid) {
        problems.push(`limit ${key}.${name} is not a non-negative integer`);
        return [];
      }
      const heading = headingOf(name, key, duplicates);
      return [
        {
          group: key,
          name,
          value: value as LimitRow['value'],
          unit: unitOf(name, entry),
          description: descriptionOf(entry),
          heading,
          anchor: anchor(heading),
        },
      ];
    });
    return [{ key, title: described.title, intro: described.intro, rows }];
  });
  if (problems.length > 0) throw new GenError(problems.join('\n  '));
  return { groups, rows: groups.flatMap((group) => group.rows) };
}

// ---------------------------------------------------------------------------
// Values in readable units. Computed, never typed.

const plural = (n: number, word: string): string => `${n} ${word}${n === 1 ? '' : 's'}`;

/** The largest unit of `units` (largest first) that divides `n` exactly and is at most `n`, or undefined. */
function exactUnit(n: number, units: readonly (readonly [string, number])[]): { word: string; count: number } | undefined {
  for (const [word, size] of units) {
    if (n >= size && n % size === 0) return { word, count: n / size };
  }
  return undefined;
}

const BYTE_UNITS = [['GiB', 1024 ** 3], ['MiB', 1024 ** 2], ['KiB', 1024]] as const;
const TIME_UNITS_MS = [['day', 86_400_000], ['hour', 3_600_000], ['minute', 60_000], ['second', 1000]] as const;
const TIME_UNITS_SECONDS = [['day', 86_400], ['hour', 3600], ['minute', 60]] as const;

/**
 * A value with its unit as text: `2 MiB (2097152 bytes)`, `2 minutes (120000 ms)`, `256 characters`, `64`. Sizes and times
 * use the largest unit that divides the value exactly, so the readable form never rounds; the exact value follows in
 * brackets.
 */
export function formatValue(value: number, unit: Unit): string {
  switch (unit) {
    case 'bytes': {
      const exact = plural(value, 'byte');
      const readable = exactUnit(value, BYTE_UNITS);
      return readable === undefined ? exact : `${readable.count} ${readable.word} (${exact})`;
    }
    case 'milliseconds': {
      const exact = `${value} ms`;
      const readable = exactUnit(value, TIME_UNITS_MS);
      return readable === undefined ? exact : `${plural(readable.count, readable.word)} (${exact})`;
    }
    case 'seconds': {
      const exact = plural(value, 'second');
      const readable = exactUnit(value, TIME_UNITS_SECONDS);
      return readable === undefined ? exact : `${plural(readable.count, readable.word)} (${exact})`;
    }
    case 'characters':
      return plural(value, 'character');
    case 'digits':
      return plural(value, 'digit');
    case 'year':
    case 'factor':
    case 'count':
      return String(value);
  }
}

/** The value text of a row: a number with its unit, or the deadlines of the entry points one per name. */
export function valueText(row: LimitRow): string {
  if (typeof row.value === 'number') return formatValue(row.value, row.unit);
  return Object.entries(row.value)
    .map(([entryPoint, ms]) => `${code(entryPoint)} ${formatValue(ms, row.unit)}`)
    .join(', ');
}

// ---------------------------------------------------------------------------
// Text with limit names: each limit a text names becomes a link to its heading.

interface Links {
  /** The anchor of a limit by name, for the names that only one group has. */
  readonly byName: ReadonlyMap<string, string>;
  readonly ambiguous: ReadonlySet<string>;
}

function linksOf(document: LimitsDocument): Links {
  const groupsOf = new Map<string, number>();
  for (const row of document.rows) groupsOf.set(row.name, (groupsOf.get(row.name) ?? 0) + 1);
  const byName = new Map<string, string>();
  const ambiguous = new Set<string>();
  for (const row of document.rows) {
    if ((groupsOf.get(row.name) ?? 0) > 1) ambiguous.add(row.name);
    else byName.set(row.name, row.anchor);
  }
  return { byName, ambiguous };
}

/** Words that start the name of a limit: a backticked word shaped so must be a limit of the file. */
const LIMIT_NAME = /^(?:max|min|fetch|plugin|cookie|storage|secureStorage|log)[A-Z][A-Za-z0-9]*$/;

/**
 * Text with each backticked limit name linked to its section (`#anchor` when `to` is empty, else `<to>#anchor`).
 * A name shaped like a limit that the file lacks fails with `context`. A name two groups share stays plain code.
 */
export function linkLimits(text: string, links: Links, context: string, to = ''): string {
  return text.replace(/`([A-Za-z][A-Za-z0-9]*)`/g, (whole, name: string) => {
    const target = links.byName.get(name);
    if (target !== undefined) return `[${whole}](${to}#${target})`;
    if (links.ambiguous.has(name) || !LIMIT_NAME.test(name)) return whole;
    throw new GenError(`limit "${name}" named in ${context} is not in policy/limits.json`);
  });
}

// ---------------------------------------------------------------------------
// Part 1: the limits.

function limitsPart(document: LimitsDocument, links: Links): string[] {
  const total = document.rows.length;
  const overview = table(
    ['Area', 'Limits', 'What it bounds'],
    document.groups.map((group) => [`[${group.title}](#${anchor(group.title)})`, String(group.rows.length), group.intro.split(/(?<=\.)\s/)[0] ?? group.intro]),
  );
  const sections = document.groups.flatMap((group) => [
    `### ${group.title}`,
    linkLimits(group.intro, links, `the description of the group ${group.key}`),
    ...group.rows.flatMap((row) => [
      `#### ${code(row.name)}${row.heading === row.name ? '' : ` (${row.group})`}`,
      `Value: ${valueText(row)}. ${linkLimits(row.description, links, `the description of ${row.group}.${row.name}`)}`,
    ]),
  ]);
  return [
    '## Limits',
    `The host enforces ${total} limits on plugins and on what it exchanges with them. Each is named as in \`policy/limits.json\`, the file that the app and this SDK share. Sizes and times are shown in a readable unit, with the exact value in brackets. A count has no unit. The sections below follow the groups of the file.`,
    'A limit name is also an anchor: every limit has a heading with that name in lower case. A name that two groups share, such as `idMaxLength`, carries its group in the heading.',
    overview,
    ...sections,
  ];
}

// ---------------------------------------------------------------------------
// Vectors: the shared cases that the app runs too.

interface VectorCase {
  readonly name: string;
  readonly description: string;
  readonly [member: string]: unknown;
}

const REAL_VECTORS = new URL('../../../../tools/plugin-fixtures/vectors/', import.meta.url);

/** One section of a shared vector file. The repository's own folder is used first; a copy of the SDK without the monorepo around it falls back to the folder next to the module. */
export function vectorCases(layout: Layout, file: string, section: string): readonly VectorCase[] {
  const own = join(layout.repoRoot, 'tools', 'plugin-fixtures', 'vectors', file);
  const path = existsSync(own) ? own : fileURLToPath(new URL(file, REAL_VECTORS));
  if (!existsSync(path)) throw new GenError(`the shared vector file tools/plugin-fixtures/vectors/${file} is not available`);
  const parsed = JSON.parse(readFileSync(path, 'utf8')) as Record<string, unknown>;
  const cases = parsed[section];
  if (!Array.isArray(cases)) throw new GenError(`tools/plugin-fixtures/vectors/${file} has no section "${section}"`);
  return cases as VectorCase[];
}

/** The named cases, in the order named; a name the vectors lack stops generation. */
export function pickCases(cases: readonly VectorCase[], names: readonly string[], context: string): VectorCase[] {
  return names.map((name) => {
    const found = cases.find((item) => item.name === name);
    if (found === undefined) throw new GenError(`${context} names the vector case "${name}", which the shared vectors lack`);
    return found;
  });
}

interface Expected {
  readonly ok?: boolean;
  readonly canonical?: string;
  readonly problem?: string;
  readonly code?: string;
  readonly field?: string;
  readonly reason?: string;
  readonly allowed?: boolean;
}

const expectedOf = (item: VectorCase): Expected => (item['expected'] ?? {}) as Expected;

/** What each `problem` of `allowlist.json` means, for the table of refused entries. A new problem stops generation until it is explained here. */
export const PATTERN_PROBLEMS: Readonly<Record<string, string>> = {
  empty: 'empty',
  'not-host-name': 'not a bare host name (a scheme, port, path, user info or other text)',
  'invalid-host-name': 'not a valid host name',
  'ip-literal': 'an IP address, in any notation',
  'local-name': 'a local or reserved name such as `localhost` or `.local`',
  'single-label': 'a single label, such as a top-level domain',
  'public-suffix': 'a public suffix',
  'wildcard-on-public-suffix': 'a wildcard on a public suffix',
  'bad-wildcard': 'a wildcard that is not one leading `*.` label',
  'any-host-needs-newer-api': '`*` in a manifest that declares an API version below 1.3',
};

const ACCEPTED_ENTRIES = ['exact-host', 'wildcard-host', 'uppercase', 'one-trailing-dot', 'idn-unicode-label', 'under-private-suffix'] as const;
const REFUSED_ENTRIES = [
  'scheme', 'port', 'path', 'userinfo', 'ipv4', 'ipv6-bracketed', 'localhost', 'dot-local', 'single-label', 'public-suffix-multi-level',
  'wildcard-tld', 'wildcard-double-star', 'wildcard-in-the-middle', 'underscore',
] as const;
const MATCH_EXAMPLES = [
  'host-exact', 'host-exact-uppercase', 'host-wildcard-one-label', 'host-exact-subdomain', 'host-wildcard-apex', 'host-wildcard-two-labels',
  'host-attacker-suffix', 'host-with-port', 'host-ipv4', 'host-any-two-labels', 'host-any-single-label', 'host-any-ipv4', 'host-any-test',
] as const;
const REDIRECT_EXAMPLES = ['off the allowlist (spec)', 'plain HTTP on an allowlisted host', 'IPv4 literal', 'allowlisted name as userinfo', 'other port', 'allowlisted host (control)'] as const;
const ADDRESS_EXAMPLES = ['loopback', 'private 10/8 (spec)', 'private 192.168/16', 'cloud metadata', 'IPv6 unique local', 'IPv4-mapped loopback (spec)', 'public then private'] as const;
const SIGN_IN_EXAMPLES = [
  'sign-in-valid', 'sign-in-exact-network-match', 'sign-in-missing-with-account', 'sign-in-without-account', 'sign-in-outside-network',
  'sign-in-apex-of-network-wildcard', 'sign-in-two-levels-below-network-wildcard', 'sign-in-wildcard-entry', 'sign-in-too-many-entries',
] as const;
const CONSISTENCY_EXAMPLES = [
  'capabilities-empty', 'capability-unknown', 'permissions-network-missing', 'permissions-secure-storage-missing', 'account-without-secure-storage',
  'secure-storage-without-account',
] as const;
/** The settings limits listed under settings, all in the `manifest` group. */
const SETTINGS_LIMITS = ['maxSettings', 'settingKeyMaxLength', 'settingLabelMaxLength', 'maxOptions', 'optionValueMaxLength', 'stringDefaultMaxLength', 'secretSettingMaxChars'] as const;

/** The description of a shared case as a reader's note: without the names of the test scenarios it comes from. */
export const noteOf = (item: Pick<VectorCase, 'description'>): string =>
  item.description.replace(/\s*\(spec: [^)]*\)/g, '').replace(/^Spec "([^"]+)"/, '$1');

const resultText = (item: VectorCase): string => {
  const expected = expectedOf(item);
  if (expected.ok === true) return 'accepted';
  return `refused: ${code(expected.code ?? '?')}${expected.field === undefined ? '' : ` at ${code(expected.field)}`}`;
};

// ---------------------------------------------------------------------------
// Part 2: the permissions.

function docOfProperty(types: TypeProgram, declaration: ts.Node, name: string, context: string): Doc {
  const symbol = types.checker.getTypeAtLocation(declaration).getProperty(name);
  if (symbol === undefined) throw new GenError(`${context} has no member ${name}`);
  const doc = docOfSymbol(types.checker, symbol, `${context}.${name}`);
  if (doc.text === '') throw new GenError(`${context}.${name} has no doc comment: add one to ${HOST_SOURCE}`);
  return doc;
}

function docOfInterface(types: TypeProgram, declaration: ts.Node, context: string, source: string): Doc {
  const type = types.checker.getTypeAtLocation(declaration);
  const symbol = type.getSymbol();
  const doc = symbol === undefined ? undefined : docOfSymbol(types.checker, symbol, context);
  if (doc === undefined || doc.text === '') throw new GenError(`${context} has no doc comment: add one to ${source}`);
  return doc;
}

/** The members of `PluginDeclaration['permissions']`, each with its type and doc comment. */
function declaredPermissions(types: TypeProgram): { name: string; type: string; doc: string }[] {
  const { checker } = types;
  const file = sourceFileOf(types, 'entry-points.d.ts');
  const declaration = findDeclaration(file, 'PluginDeclaration');
  const permissions = checker.getTypeAtLocation(declaration).getProperty('permissions');
  if (permissions === undefined) throw new GenError(`PluginDeclaration has no permissions member (${ENTRY_POINTS_SOURCE})`);
  const type = checker.getNonNullableType(checker.getTypeOfSymbolAtLocation(permissions, declaration));
  return type.getProperties().map((symbol) => {
    const doc = docOfSymbol(checker, symbol, `PluginDeclaration.permissions.${symbol.name}`);
    if (doc.text === '') throw new GenError(`PluginDeclaration.permissions.${symbol.name} has no doc comment: add one to ${ENTRY_POINTS_SOURCE}`);
    const memberType = checker.getNonNullableType(checker.getTypeOfSymbolAtLocation(symbol, declaration));
    return { name: symbol.name, type: checker.typeToString(memberType), doc: doc.text };
  });
}

function limitValueText(document: LimitsDocument, group: string, name: string, context: string): string {
  const row = document.rows.find((item) => item.group === group && item.name === name);
  if (row === undefined) throw new GenError(`${context} names the limit ${group}.${name}, which policy/limits.json lacks`);
  return valueText(row);
}

function fragment(layout: Layout, relative: string): string {
  const path = join(layout.repoRoot, SDK_DIR, 'src', 'docs', 'fragments', relative);
  if (!existsSync(path)) throw new GenError(`the fragment ${SDK_DIR}/src/docs/fragments/${relative} is missing`);
  return readFileSync(path, 'utf8').trim();
}

function permissionsPart(layout: Layout, types: TypeProgram, document: LimitsDocument, links: Links): string[] {
  const hostFile = sourceFileOf(types, 'host.d.ts');
  const capabilities = readCapabilityMap(types).capabilities.map((capability) => capability.name);

  // Declared permissions: types and doc comments of the declaration the manifest is checked against.
  const declared = declaredPermissions(types);
  const declaredTable = table(
    ['Manifest field', 'Type', 'What it means'],
    declared.map((member) => [code(`permissions.${member.name}`), code(member.type), linkLimits(member.doc, links, `permissions.${member.name}`)]),
  );

  // What a grant adds to `host`: the HostGrants flags and the messages of the members that need them.
  const grants = interfaceFields(types, findDeclaration(hostFile, 'HostGrants') as ts.InterfaceDeclaration, HOST_SOURCE, 'Optional').filter((field) => field.name !== 'apiVersion');
  const grantsTable = table(
    ['Grant', 'What it is'],
    grants.map((field) => [code(field.name), field.doc.text]),
  );
  const notGranted = [...hostFile.text.matchAll(/NotGranted<'([^']+)'>/g)].map((match) => match[1] ?? '');
  if (notGranted.length === 0) throw new GenError(`${HOST_SOURCE} has no NotGranted message: the grants cannot be listed`);

  // Allowlist rules.
  const patterns = vectorCases(layout, 'allowlist.json', 'patternCases');
  const acceptedRows = pickCases(patterns, ACCEPTED_ENTRIES, 'the accepted allowlist entries').map((item) => {
    const expected = expectedOf(item);
    if (expected.ok !== true) throw new GenError(`vector case ${item.name} is no longer accepted: the page lists it as accepted`);
    return [code(String(item['pattern'])), `accepted as ${code(expected.canonical ?? '')}`, noteOf(item)];
  });
  const refusedRows = pickCases(patterns, REFUSED_ENTRIES, 'the refused allowlist entries').map((item) => {
    const expected = expectedOf(item);
    if (expected.ok !== false) throw new GenError(`vector case ${item.name} is no longer refused: the page lists it as refused`);
    const meaning = PATTERN_PROBLEMS[expected.problem ?? ''];
    if (meaning === undefined) throw new GenError(`the allowlist vectors give the problem "${expected.problem}" (case ${item.name}), which gen-limits-page.ts does not explain`);
    return [code(String(item['pattern'])), `refused: ${meaning}`, noteOf(item)];
  });
  const knownProblems = new Set(patterns.map((item) => expectedOf(item).problem).filter((problem): problem is string => problem !== undefined));
  for (const problem of knownProblems) {
    if (!(problem in PATTERN_PROBLEMS)) throw new GenError(`the allowlist vectors give the problem "${problem}", which gen-limits-page.ts does not explain`);
  }
  const matches = pickCases(vectorCases(layout, 'allowlist.json', 'matchCases'), MATCH_EXAMPLES, 'the allowlist match examples').map((item) => [
    (item['patterns'] as string[]).map((pattern) => code(pattern)).join(', '),
    code(String(item['host'])),
    expectedOf(item).allowed === true ? 'allowed' : 'refused',
    noteOf(item),
  ]);
  const fetchVectors = (section: string): readonly VectorCase[] => vectorCases(layout, 'fetch-safety.json', section);
  const redirects = pickCases(fetchVectors('redirectCases'), REDIRECT_EXAMPLES, 'the redirect examples').map((item) => {
    const expected = expectedOf(item);
    return [code(String(item['location'])), expected.ok === true ? 'followed' : `refused: ${code(expected.code ?? '')} reason ${code(expected.reason ?? '')}`, noteOf(item)];
  });
  const addresses = pickCases(fetchVectors('addressCases'), ADDRESS_EXAMPLES, 'the address examples').map((item) => {
    const expected = expectedOf(item);
    return [(item['addresses'] as string[]).map((address) => code(address)).join(', '), `refused: ${code(expected.code ?? '')} reason ${code(expected.reason ?? '')}`, noteOf(item)];
  });

  // Sign-in domains.
  const manifestCases = vectorCases(layout, 'manifest.json', 'cases');
  const signInRows = pickCases(manifestCases, SIGN_IN_EXAMPLES, 'the sign-in examples').map((item) => [noteOf(item), resultText(item)]);
  const consistencyRows = pickCases(manifestCases, CONSISTENCY_EXAMPLES, 'the permission consistency examples').map((item) => [noteOf(item), resultText(item)]);

  const hostAuth = findDeclaration(hostFile, 'HostAuth');
  const authDoc = docOfInterface(types, hostAuth, 'HostAuth', HOST_SOURCE);
  const urlDoc = docOfProperty(types, findDeclaration(hostFile, 'SignInOptions'), 'url', 'SignInOptions');
  const callbackDoc = docOfProperty(types, hostAuth, 'callbackUrl', 'HostAuth');
  const secureDoc = docOfInterface(types, findDeclaration(hostFile, 'HostSecureStorage'), 'HostSecureStorage', HOST_SOURCE);

  const settingsLimits = SETTINGS_LIMITS.map((name) => {
    const row = document.rows.find((item) => item.group === 'manifest' && item.name === name);
    if (row === undefined) throw new GenError(`the settings limits name manifest.${name}, which policy/limits.json lacks`);
    return [`[${code(name)}](#${row.anchor})`, valueText(row)];
  });

  const consent = fragment(layout, CONSENT_FRAGMENT);
  for (const capability of capabilities) {
    if (!consent.includes(`| \`${capability}\` |`)) throw new GenError(`${SDK_DIR}/src/docs/fragments/${CONSENT_FRAGMENT} has no row for the capability ${capability}`);
  }

  return [
    '## Permissions',
    `A manifest asks for what the plugin needs. The app shows every request to the user before installing, and the host refuses everything else. This page lists the requests and the rules the host applies to them. The [manifest reference](manifest.md) lists every manifest field. Examples below come from the shared vectors that the app runs too.`,
    '### Capabilities',
    `A manifest declares at least one capability: ${capabilities.map((name) => code(name)).join(', ')}. Each capability requires entry points, which [the entry points reference](entry-points.md#capabilities) lists. A plugin that declares \`account\` must also set \`permissions.secureStorage\` to \`true\` and list its sign-in domains.`,
    '### What the manifest asks for',
    declaredTable,
    'A grant adds a member to `host`. Without the grant the member does not exist at run time, and using it is a compile error.',
    grantsTable,
    `Without a grant the compiler reports one of:\n\n${notGranted.map((message) => `- ${code(message)}`).join('\n')}`,
    '### What the user reads',
    consent,
    '### Network access',
    `\`permissions.network\` lists the hosts \`host.fetch\` may reach. An empty list means no network access. The list holds at most ${limitValueText(document, 'manifest', 'maxNetworkPatterns', 'the network allowlist')} entries (${linkLimits('`maxNetworkPatterns`', links, 'the network section')}). An entry is a bare host name or one wildcard label followed by a host name.`,
    [
      '- An exact entry, such as `librivox.org`, allows that host and not its subdomains.',
      '- A wildcard entry, such as `*.archive.org`, allows hosts exactly one label below it, and not the host itself. List both to allow both.',
      '- The host normalises each entry: it lowercases ASCII, removes one trailing dot and turns a Unicode label into its A-label. Two entries that are equal after normalising are duplicates.',
      '- The host refuses an IP address, a local or reserved name, a public suffix and a wildcard on a public suffix.',
      '- The entry `*`, since API 1.3, allows any public website. It may stand beside named hosts. It never allows an IP address, a single-label name, a local or reserved name, or a name under `.test`. A manifest that declares an earlier API version is refused. See [Contact any website](../guides/security.md#contact-any-website).',
    ].join('\n'),
    'Entries the host accepts and refuses:',
    table(['Entry', 'Result', 'Why'], [...acceptedRows, ...refusedRows]),
    'How an allowlist matches a host:',
    table(['Allowlist', 'Host', 'Result', 'Why'], matches),
    'The host checks every redirect hop against the allowlist again, and every hop must use `https` on port 443 and carry no user info. A redirect target of these kinds:',
    table(['Target', 'Result', 'Why'], redirects),
    'The host also checks the addresses a name resolves to. It refuses the request when any address is not public:',
    table(['Addresses', 'Result', 'Why'], addresses),
    '### Secure storage permission',
    linkLimits(firstParagraph(secureDoc), links, 'HostSecureStorage'),
    '### Sign-in domains',
    `\`permissions.signIn\` lists the exact hosts a sign-in page may use. It is required, and not empty, with the \`account\` capability, and refused without it. It holds at most ${limitValueText(document, 'manifest', 'maxSignInDomains', 'the sign-in domains')} entries (${linkLimits('`maxSignInDomains`', links, 'the sign-in section')}). Each entry follows the network entry rules, except that a wildcard is refused. The network allowlist must match each sign-in host.`,
    table(['Case', 'Result'], signInRows),
    linkLimits(firstParagraph(authDoc), links, 'HostAuth'),
    linkLimits(urlDoc.text, links, 'SignInOptions.url'),
    linkLimits(callbackDoc.text, links, 'HostAuth.callbackUrl'),
    '### Rules between fields',
    table(['Case', 'Result'], consistencyRows),
    '### Settings',
    'A manifest may declare settings that the user edits in the app. The settings reference is part of the manifest reference. These limits bound them:',
    table(['Limit', 'Value'], settingsLimits),
    '### What this page does not generate',
    'This page lists the permissions and the rules that the types, the shared vectors and `limits.json` state. It does not list every manifest field. The [manifest reference](manifest.md) owns the full field list, with each type and rule.',
  ];
}

// ---------------------------------------------------------------------------
// Part 3: the trust levels.

/** The two trust levels of v1, as the app writes them (the `trust` column of the install record). */
export const TRUST_LEVELS = ['first-party', 'unverified'] as const;

/** How a package's signature ends up, by the names of `package.json` vectors, and the level each gives. */
const SIGNATURE_OUTCOMES: Readonly<Record<string, { level: (typeof TRUST_LEVELS)[number]; text: string }>> = {
  'first-party': { level: 'first-party', text: 'Signed by a key in the app\'s first-party key file.' },
  'publisher-signed-pinned': { level: 'unverified', text: 'Signed by a key that is not first-party and that the app already pins.' },
  'publisher-signed-unknown': { level: 'unverified', text: 'Signed by a key that is not first-party and that the app has not seen.' },
  unsigned: { level: 'unverified', text: 'Not signed.' },
};

function trustPart(layout: Layout): string[] {
  const cases = vectorCases(layout, 'package.json', 'cases');
  const counts = new Map<string, number>();
  for (const item of cases) {
    const expected = item['expected'] as { ok?: boolean; trust?: string } | undefined;
    if (expected?.ok === true && expected.trust !== undefined) counts.set(expected.trust, (counts.get(expected.trust) ?? 0) + 1);
  }
  for (const outcome of counts.keys()) {
    if (!(outcome in SIGNATURE_OUTCOMES)) throw new GenError(`the package vectors give the signature outcome "${outcome}", which gen-limits-page.ts does not map to a trust level`);
  }
  const rows = Object.entries(SIGNATURE_OUTCOMES).map(([outcome, info]) => {
    if (!counts.has(outcome)) throw new GenError(`the package vectors have no case for the signature outcome "${outcome}"`);
    return [info.text, code(info.level), String(counts.get(outcome))];
  });
  const levels = TRUST_LEVELS.map((level) => code(level)).join(' and ');
  return [
    '## Trust levels',
    `Golpo v1 has exactly two trust levels: ${levels}. The app decides when it installs a package, from its signature. A signature is a detached \`signature\` file, made with \`golpo-plugin sign\`. A package is \`first-party\` only when a key in the app's trust store signed it. The trust store holds the first-party keys that ship inside the app. Every other package is \`unverified\`: unsigned, or signed by any other key.`,
    table(['How the package is signed', 'Trust level', 'Cases in the shared package vectors'], rows),
    'A third party cannot obtain `first-party`: the keys are fixed in the app, and the private key stays with Golpo. A plugin you publish is `unverified`, signed or not. Sign it anyway: the app pins the key, so only you can update the plugin.',
    '### What each level means to the user and to your plugin',
    fragment(layout, TRUST_FRAGMENT),
  ];
}

// ---------------------------------------------------------------------------
// The page.

export function generateLimitsPage(layout: Layout): string {
  const document = loadLimitsDocument(layout);
  const links = linksOf(document);
  const types = loadTypeProgram(layout);
  const version = apiVersionOf(types);
  const blocks = [
    frontMatter('Limits, permissions and trust levels', version),
    '# Limits, permissions and trust levels',
    generatedNotice(NOTICE_SOURCE, SCRIPT),
    'This page lists what the host limits, what a manifest can ask for, and how Golpo trusts a plugin. The limits come from `policy/limits.json`. The permission rules come from the SDK types and the shared test vectors. The trust levels come from the package vectors and a short hand-written section on what the user sees.',
    ...limitsPart(document, links),
    ...permissionsPart(layout, types, document, links),
    ...trustPart(layout),
  ];
  const text = page(blocks);

  // The guard: every limit of the file has its heading.
  for (const row of document.rows) {
    const heading = `#### ${code(row.name)}${row.heading === row.name ? '' : ` (${row.group})`}\n`;
    if (!text.includes(`\n${heading}`)) throw new GenError(`${row.group}.${row.name} is not rendered in the page`);
  }
  return text;
}

export const limitsGenerator: Generator = {
  script: SCRIPT,
  page: PAGE,
  generate: generateLimitsPage,
};

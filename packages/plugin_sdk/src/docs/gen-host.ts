// The host API reference page (`reference/host-api.md`), generated from `types/host.d.ts`.
//
// The generator asks the compiler for the type of `host` as a plugin sees it when its manifest grants everything,
// walks every member of it (nested members included), and renders each with its signature, doc comment, grant and
// limits. A member without a doc comment, or a limit the doc comments name that `policy/limits.json` lacks, stops
// generation, so a new host function cannot ship undocumented.
import ts from 'typescript';
import { type Generator, GenError, code, fence, frontMatter, generatedNotice, page, table } from './gen-core.js';
import {
  type Doc,
  EMPTY_DOC,
  type NamedType,
  type TypeProgram,
  docOfSignature,
  docOfSymbol,
  findDeclaration,
  loadTypeProgram,
  nodeText,
  referencedTypes,
  signatureText,
  sourceFileOf,
  typeText,
} from './gen-ts.js';
import { type Limits, SDK_DIR, formatLimit, limitsNamedIn, loadLimits } from './gen-limits.js';
import type { Layout } from './paths.js';

const SOURCE = 'packages/plugin_sdk/types/host.d.ts';

/**
 * A probe file the program contains next to the real types: `host` as a plugin sees it when the manifest grants
 * everything (every key of `HostGrants` but `apiVersion`), and when it grants nothing (to find what grants what).
 */
const PROBE_NAME = '__docs_probe.d.ts';
const PROBE = `import type { Host, HostGrants } from './host.js';
export type FullHost = Host<{ readonly [K in Exclude<keyof HostGrants, 'apiVersion'>]-?: true }>;
export type BareHost = Host<Record<never, never>>;
`;

interface Signature {
  readonly text: string;
  readonly doc: Doc;
}

interface Property {
  readonly text: string;
  readonly doc: Doc;
}

interface Member {
  readonly path: readonly string[];
  /** Doc comment text and tags: the member's own, else the one of its type. */
  readonly doc: Doc;
  readonly kind: 'value' | 'function' | 'constructor' | 'group';
  /** The type of a `value` member. */
  readonly valueType: string;
  readonly signatures: readonly Signature[];
  readonly children: readonly Member[];
  /** For a constructor: the interface of the objects it makes, and its members. */
  readonly instance: { readonly doc: Doc; readonly properties: readonly Property[]; readonly declaration: ts.InterfaceDeclaration } | undefined;
  /** Declarations the member's type is written in: the page shows them as the member, not as types. */
  readonly typeDeclarations: readonly ts.Declaration[];
  /** Nodes whose type references the page must be able to explain. */
  readonly seeds: readonly ts.Node[];
}

const nameOf = (path: readonly string[]): string => `host.${path.join('.')}`;

/** The tags a doc comment may carry. Anything else would be dropped silently, so it is refused. */
const KNOWN_TAGS = new Set(['param', 'returns', 'throws', 'deprecated', 'since']);

function checkTags(doc: Doc, context: string): void {
  for (const tag of doc.tags) {
    if (!KNOWN_TAGS.has(tag.name)) throw new GenError(`the doc comment of ${context} has the tag @${tag.name}, which the host API page does not render`);
  }
}

function grantOf(types: TypeProgram, bare: ts.Type, name: string, enclosing: ts.Node): string | undefined {
  const symbol = bare.getProperty(name);
  if (symbol === undefined) return undefined;
  const type = types.checker.getTypeOfSymbolAtLocation(symbol, enclosing);
  if (type.symbol?.name !== 'NotGranted') return undefined;
  const argument = types.checker.getTypeArguments(type as ts.TypeReference)[0];
  if (argument === undefined || !argument.isStringLiteral()) throw new GenError(`NotGranted of host.${name} has no message`);
  const match = /^host\.[\w.]+ needs (.+)$/.exec(argument.value);
  if (match === null) throw new GenError(`the NotGranted message of host.${name} ("${argument.value}") is not "host.${name} needs <grant>"`);
  return match[1] ?? '';
}

interface Context {
  readonly types: TypeProgram;
  readonly hostFile: ts.SourceFile;
  readonly enclosing: ts.Node;
}

function declarationsOf(type: ts.Type): ts.Declaration[] {
  return [...((type.aliasSymbol ?? type.symbol)?.declarations ?? [])];
}

function buildMember(ctx: Context, symbol: ts.Symbol, path: readonly string[]): Member {
  const { checker } = ctx.types;
  const context = nameOf(path);
  const type = checker.getTypeOfSymbolAtLocation(symbol, ctx.enclosing);
  const typeSymbol = type.aliasSymbol ?? type.symbol;
  let doc = docOfSymbol(checker, symbol, context);
  if (typeSymbol !== undefined && path.length === 1) {
    // The member's own comment says what it is; the comment of its type says how it works. Both are kept.
    const typeDoc = docOfSymbol(checker, typeSymbol, context);
    if (doc.text === '') doc = typeDoc;
    else if (typeDoc.text !== '' && typeDoc.text !== doc.text) doc = { text: `${doc.text}\n\n${typeDoc.text}`, tags: [...doc.tags, ...typeDoc.tags] };
  }
  if (doc.text === '') throw new GenError(`${context} has no doc comment: add one to ${SOURCE}`);
  checkTags(doc, context);

  const name = path[path.length - 1] ?? '';
  const constructSignatures = type.getConstructSignatures();
  const callSignatures = type.getCallSignatures();
  const signature = (sig: ts.Signature, prefix: string): Signature => ({
    text: signatureText(checker, sig, prefix, ctx.enclosing),
    doc: docOfSignature(checker, sig, context),
  });
  const signatureNodes = (list: readonly ts.Signature[]): ts.Node[] => list.flatMap((sig) => (sig.declaration === undefined ? [] : [sig.declaration]));
  const base = { path, doc, typeDeclarations: declarationsOf(type) };

  if (constructSignatures.length > 0) {
    const prototype = type.getProperty('prototype');
    const instanceDeclaration = prototype === undefined ? undefined : declarationsOf(checker.getTypeOfSymbolAtLocation(prototype, ctx.enclosing)).find(ts.isInterfaceDeclaration);
    if (instanceDeclaration === undefined) throw new GenError(`${context} makes objects, but its prototype is not a declared interface`);
    const instanceSymbol = checker.getSymbolAtLocation(instanceDeclaration.name);
    const properties = instanceDeclaration.members.map((member): Property => {
      const memberName = member.name === undefined ? '' : member.name.getText(ctx.hostFile);
      const memberSymbol = member.name === undefined ? undefined : checker.getSymbolAtLocation(member.name);
      const memberContext = `${context} (${memberName})`;
      const memberDoc = memberSymbol === undefined ? EMPTY_DOC : docOfSymbol(checker, memberSymbol, memberContext);
      if (memberDoc.text === '') throw new GenError(`${memberContext} has no doc comment: add one to ${SOURCE}`);
      return { text: nodeText(member, ctx.hostFile, true), doc: memberDoc };
    });
    const instanceDoc = instanceSymbol === undefined ? EMPTY_DOC : docOfSymbol(checker, instanceSymbol, `${context} (the error)`);
    return {
      ...base,
      kind: 'constructor',
      valueType: '',
      signatures: [
        ...constructSignatures.map((sig) => signature(sig, `new ${name}`)),
        ...callSignatures.map((sig) => signature(sig, name)),
      ],
      children: [],
      instance: { doc: instanceDoc, properties, declaration: instanceDeclaration },
      seeds: [...signatureNodes(constructSignatures), ...signatureNodes(callSignatures), instanceDeclaration],
    };
  }
  if (callSignatures.length > 0) {
    return {
      ...base,
      kind: 'function',
      valueType: '',
      signatures: callSignatures.map((sig) => signature(sig, name)),
      children: [],
      instance: undefined,
      seeds: signatureNodes(callSignatures),
    };
  }
  const properties = type.getProperties();
  if (type.flags & ts.TypeFlags.Object && properties.length > 0) {
    const children = properties.map((child) => buildMember(ctx, child, [...path, child.name]));
    return { ...base, kind: 'group', valueType: '', signatures: [], children, instance: undefined, seeds: children.flatMap((child) => child.seeds) };
  }
  const declaration = symbol.declarations?.[0];
  return {
    ...base,
    kind: 'value',
    valueType: typeText(checker, type, ctx.enclosing),
    signatures: [],
    children: [],
    instance: undefined,
    seeds: declaration === undefined ? [] : [declaration],
  };
}

/** The highest API minor the types declare: the largest key of `ApiMinorsUpTo`. */
function apiVersionOf(types: TypeProgram, hostFile: ts.SourceFile): string {
  const declaration = findDeclaration(hostFile, 'ApiMinorsUpTo');
  const type = types.checker.getTypeAtLocation(declaration);
  const versions = type.getProperties().map((property) => property.name);
  const number = (version: string): number[] => version.split('.').map(Number);
  const latest = versions
    .filter((version) => /^\d+\.\d+$/.test(version))
    .sort((a, b) => (number(a)[0] ?? 0) - (number(b)[0] ?? 0) || (number(a)[1] ?? 0) - (number(b)[1] ?? 0))
    .pop();
  if (latest === undefined) throw new GenError('ApiMinorsUpTo in host.d.ts declares no API version');
  return latest;
}

function flatten(members: readonly Member[]): Member[] {
  return members.flatMap((member) => [member, ...flatten(member.children)]);
}

const firstParagraph = (doc: Doc): string => doc.text.split('\n\n')[0] ?? '';

/** The first sentence of a text. */
function firstSentence(text: string): string {
  const match = /^.*?[.!?](?=\s+[A-Z`]|$)/s.exec(text);
  return match?.[0] ?? text;
}

function grantText(grant: string | undefined): string {
  if (grant === undefined) return 'nothing (every plugin has it).';
  return `${grant.replace(/permissions\.\w+(?:: true)?/g, (token) => code(token))}.`;
}

/** The text of every tag as one string, for the scan for limit names. */
const allText = (doc: Doc): string => [doc.text, ...doc.tags.map((tag) => tag.text)].join('\n');

class Renderer {
  constructor(
    private readonly limits: Limits,
    private readonly hostFile: ts.SourceFile,
    private readonly types: TypeProgram,
  ) {}

  private limitBlock(texts: readonly string[], context: string): string {
    const names: string[] = [];
    for (const text of texts) for (const name of limitsNamedIn(text, this.limits, context)) if (!names.includes(name)) names.push(name);
    if (names.length === 0) return '';
    const items = names.map((name) => `- ${code(name)}: ${formatLimit(name, this.limits.values.get(name) ?? 0)}`);
    return ['Limits named above, from `policy/limits.json`:', '', ...items].join('\n');
  }

  private tagBlocks(doc: Doc): string[] {
    const blocks: string[] = [];
    const tags = (name: string): string[] => doc.tags.filter((tag) => tag.name === name).map((tag) => tag.text);
    const params = tags('param').map((text) => {
      const match = /^(\S+)\s*(.*)$/s.exec(text);
      return `- ${code(match?.[1] ?? text)}: ${match?.[2] ?? ''}`.trimEnd();
    });
    if (params.length > 0) blocks.push(['Parameters:', '', ...params].join('\n'));
    for (const text of tags('returns')) blocks.push(`Returns: ${text}`);
    const throws = tags('throws').map((text) => `- ${text}`);
    if (throws.length > 0) blocks.push(['Throws:', '', ...throws].join('\n'));
    for (const text of tags('deprecated')) blocks.push(`Deprecated: ${text}`);
    for (const text of tags('since')) blocks.push(`Since API ${text}.`);
    return blocks;
  }

  member(member: Member, grant: string | undefined, top: boolean): string[] {
    const name = nameOf(member.path);
    const level = Math.min(member.path.length + 1, 6);
    const blocks: string[] = [`${'#'.repeat(level)} ${code(name)}`, member.doc.text];
    if (top) blocks.push(`Granted by: ${grantText(grant)}`);
    if (member.kind === 'value') blocks.push(`Type: ${code(member.valueType)}.`);
    if (member.signatures.length > 0) {
      blocks.push(fence('ts illustrative', member.signatures.map((sig) => sig.text)));
      if (member.signatures.length > 1) {
        for (const sig of member.signatures) {
          if (sig.doc.text !== '' && sig.doc.text !== member.doc.text) blocks.push(`The form ${code(sig.text)}: ${sig.doc.text}`);
        }
      }
    }
    blocks.push(...this.tagBlocks(member.doc));
    const texts = [allText(member.doc), ...member.signatures.map((sig) => (sig.doc.text === member.doc.text ? '' : allText(sig.doc)))];
    if (member.instance !== undefined) {
      const { instance } = member;
      if (instance.doc.text !== '') blocks.push(instance.doc.text);
      blocks.push(['The error has these members:', '', ...instance.properties.map((p) => `- ${code(p.text)}: ${p.doc.text}`)].join('\n'));
      texts.push(allText(instance.doc), ...instance.properties.map((p) => allText(p.doc)));
    }
    blocks.push(this.limitBlock(texts, name));
    for (const child of member.children) blocks.push(...this.member(child, grant, false));
    return blocks;
  }

  type(declaration: NamedType): string[] {
    const { checker } = this.types;
    const name = declaration.name.text;
    const symbol = checker.getSymbolAtLocation(declaration.name);
    const doc = symbol === undefined ? EMPTY_DOC : docOfSymbol(checker, symbol, name);
    checkTags(doc, name);
    const blocks: string[] = [`### ${code(name)}`, doc.text];
    const texts = [allText(doc)];
    const typeParameters = declaration.typeParameters?.map((parameter) => parameter.getText(this.hostFile)) ?? [];
    if (typeParameters.length > 0) blocks.push(`Type parameters: ${typeParameters.map(code).join(', ')}.`);
    if (ts.isInterfaceDeclaration(declaration)) {
      const parents = declaration.heritageClauses?.flatMap((clause) => clause.types.map((type) => type.getText(this.hostFile))) ?? [];
      if (parents.length > 0) blocks.push(`Extends: ${parents.map(code).join(', ')}.`);
      const items = declaration.members.map((member) => {
        const memberSymbol = member.name === undefined ? undefined : checker.getSymbolAtLocation(member.name);
        const memberDoc = memberSymbol === undefined ? EMPTY_DOC : docOfSymbol(checker, memberSymbol, `${name} member`);
        texts.push(allText(memberDoc));
        return `- ${code(nodeText(member, this.hostFile, true))}${memberDoc.text === '' ? '' : `: ${memberDoc.text.replace(/\n\n/g, ' ')}`}`;
      });
      if (items.length > 0) blocks.push(items.join('\n'));
    } else if (isStringUnion(declaration.type)) {
      const values = literalValues(declaration.type).map((value) => code(value));
      blocks.push(`The values are ${values.join(', ')}.`);
    } else {
      blocks.push(fence('ts illustrative', [nodeText(declaration, this.hostFile, false)]));
    }
    blocks.push(this.limitBlock(texts, name));
    return blocks;
  }
}

function isStringUnion(node: ts.TypeNode): boolean {
  const parts = ts.isUnionTypeNode(node) ? node.types : [node];
  return parts.every((part) => ts.isLiteralTypeNode(part) && ts.isStringLiteral(part.literal));
}

function literalValues(node: ts.TypeNode): string[] {
  const parts = ts.isUnionTypeNode(node) ? node.types : [node];
  return parts.map((part) => (ts.isLiteralTypeNode(part) && ts.isStringLiteral(part.literal) ? part.literal.text : ''));
}

/** Builds the page text. Exported for tests; the generator below is the one the CLI runs. */
export function generateHostPage(layout: Layout): string {
  const limits = loadLimits(layout);
  const types = loadTypeProgram(layout, [{ name: PROBE_NAME, text: PROBE }]);
  const hostFile = sourceFileOf(types, 'host.d.ts');
  const probeFile = sourceFileOf(types, PROBE_NAME);
  const probe = (name: string): ts.Type => types.checker.getTypeAtLocation(findDeclaration(probeFile, name));
  const ctx: Context = { types, hostFile, enclosing: hostFile };
  const version = apiVersionOf(types, hostFile);
  const bare = probe('BareHost');

  const members = probe('FullHost')
    .getProperties()
    .map((symbol) => buildMember(ctx, symbol, [symbol.name]));
  const grants = new Map(members.map((member) => [member.path[0] ?? '', grantOf(types, bare, member.path[0] ?? '', hostFile)]));

  const renderer = new Renderer(limits, hostFile, types);
  const exclude = new Set(
    flatten(members).flatMap((member) => [...member.typeDeclarations, ...(member.instance === undefined ? [] : [member.instance.declaration])]),
  );
  const named = referencedTypes(types, flatten(members).flatMap((member) => member.seeds), exclude);

  const overview = flatten(members).map((member) => [
    code(nameOf(member.path)),
    grantText(grants.get(member.path[0] ?? '')),
    firstSentence(firstParagraph(member.doc)),
  ]);
  const blocks: string[] = [
    frontMatter('Host API reference', version),
    '# Host API reference',
    generatedNotice(SOURCE, 'docs:gen:host'),
    `The \`host\` object is how a plugin reaches the network, its storage, its settings, the log and the sign-in sheet. This page lists every member of \`host\` in host API ${version}: its signature, what grants it, its limits and its errors.`,
    'A member that your manifest does not grant is missing from `host` at run time, and using it is a compile error. The signatures below are the declarations you compile against. The limits come from `policy/limits.json`.',
    '## Members',
    table(['Member', 'Granted by', 'Summary'], overview),
    ...members.flatMap((member) => renderer.member(member, grants.get(member.path[0] ?? ''), true)),
    '## Types',
    'These types appear in the signatures above.',
    ...named.flatMap((declaration) => renderer.type(declaration)),
  ];
  const text = page(blocks);

  // The guard: every member of `host` found by walking its type has a section in the page.
  for (const member of flatten(members)) {
    const heading = `${'#'.repeat(Math.min(member.path.length + 1, 6))} ${code(nameOf(member.path))}\n`;
    if (!text.includes(`\n${heading}`)) throw new GenError(`${nameOf(member.path)} is not rendered in the page (${SDK_DIR}/types/host.d.ts)`);
  }
  return text;
}

export const hostGenerator: Generator = {
  script: 'docs:gen:host',
  page: 'reference/host-api.md',
  generate: generateHostPage,
};

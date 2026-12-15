// The entry-point reference page (`reference/entry-points.md`), generated from `types/entry-points.d.ts` and the
// data shapes of `types/contracts.d.ts`.
//
// The generator walks `EntryPoints` (every method is an entry point), asks the compiler for the capability maps
// (`CapabilityEntryPoints`, `CapabilityOptionalEntryPoints`, `OptionalEntryPointsSince`), and renders each entry point
// with its arguments, result, errors, deadline and limits, then every data shape the signatures reach with a table of
// its fields. Generation stops when an entry point is missing from the capability map, an entry point or a field has no
// doc comment, a doc comment names a capability other than the map's, or a limit name is unknown, so a new entry point
// or field cannot ship undocumented.
import ts from 'typescript';
import { type Generator, GenError, anchor, code, fence, frontMatter, generatedNotice, page, table } from './gen-core.js';
import {
  type Doc,
  type Field,
  type NamedType,
  type TypeProgram,
  allText,
  apiVersionOf,
  checkTags,
  docOfSymbol,
  findDeclaration,
  firstParagraph,
  firstSentence,
  interfaceFields,
  loadTypeProgram,
  nodeText,
  referencedTypes,
  signatureText,
  sourceFileOf,
} from './gen-ts.js';
import { type CallDeadlines, type Limits, SDK_DIR, formatLimit, limitsNamedIn, loadCallDeadlines, loadLimits } from './gen-limits.js';
import type { Layout } from './paths.js';

const SOURCE = 'packages/plugin_sdk/types/entry-points.d.ts';
const SOURCE_IN_SDK = `${SDK_DIR}/types/entry-points.d.ts`;
const CONTRACTS_IN_SDK = `${SDK_DIR}/types/contracts.d.ts`;
const HOST_PAGE = 'host-api.md';
/** The generic alias of contracts.d.ts that marks a field as optional. */
const OPTIONAL_WRAPPER = 'Optional';

/** The capabilities of the types: what each requires and what each allows, and the entry points a minor adds. */
export interface CapabilityMap {
  /** In declaration order. */
  readonly capabilities: readonly {
    readonly name: string;
    readonly required: readonly string[];
    readonly optional: readonly string[];
  }[];
  /** API minor to the entry points it adds, in declaration order. */
  readonly since: readonly { readonly version: string; readonly entryPoints: readonly string[] }[];
}

interface Argument {
  readonly name: string;
  readonly typeText: string;
  readonly node: ts.TypeNode;
  readonly description: string;
}

interface EntryPoint {
  readonly name: string;
  readonly capability: string;
  readonly required: boolean;
  readonly doc: Doc;
  /** The doc text after the `` `name` (capability `x`): `` lead. */
  readonly body: string;
  readonly signature: string;
  readonly args: readonly Argument[];
  readonly resultText: string;
  readonly resultNode: ts.TypeNode;
}

/** The string literal names a type is made of: `never` is none, a union its members. */
function literalNames(type: ts.Type, context: string): string[] {
  if (type.flags & ts.TypeFlags.Never) return [];
  const parts = type.isUnion() ? type.types : [type];
  return parts.map((part) => {
    if (!part.isStringLiteral()) throw new GenError(`${context} must be made of string literal types`);
    return part.value;
  });
}

function propertiesOf(types: TypeProgram, declaration: ts.Node): { name: string; type: ts.Type }[] {
  const type = types.checker.getTypeAtLocation(declaration);
  return type.getProperties().map((symbol) => ({ name: symbol.name, type: types.checker.getTypeOfSymbolAtLocation(symbol, declaration) }));
}

/** The capability table, read from the types by the compiler. Exported for the test that compares it with the run-time table. */
export function readCapabilityMap(types: TypeProgram): CapabilityMap {
  const file = sourceFileOf(types, 'entry-points.d.ts');
  const requiredDeclaration = findDeclaration(file, 'CapabilityEntryPoints');
  const optionalDeclaration = findDeclaration(file, 'CapabilityOptionalEntryPoints');
  const optional = new Map(propertiesOf(types, optionalDeclaration).map((p) => [p.name, literalNames(p.type, `CapabilityOptionalEntryPoints.${p.name}`)]));
  const capabilities = propertiesOf(types, requiredDeclaration).map((p) => ({
    name: p.name,
    required: literalNames(p.type, `CapabilityEntryPoints.${p.name}`),
    optional: optional.get(p.name) ?? [],
  }));
  for (const name of optional.keys()) {
    if (!capabilities.some((capability) => capability.name === name)) {
      throw new GenError(`CapabilityOptionalEntryPoints lists ${name}, which CapabilityEntryPoints does not`);
    }
  }
  const sinceDeclaration = findDeclaration(file, 'OptionalEntryPointsSince');
  const since = propertiesOf(types, sinceDeclaration).map((p) => ({
    version: p.name,
    entryPoints: p.type.getProperties().map((property) => property.name),
  }));
  return { capabilities, since };
}

/** The doc text of an entry point is `` `name` (capability `x`): what it does ``; the lead is checked and cut off. */
function splitLead(name: string, text: string): { capability: string; body: string } {
  const match = /^`(\w+)` \(capability `([\w-]+)`\):\s*(.*)$/s.exec(text);
  if (match === null || match[1] !== name) {
    throw new GenError(`the doc comment of ${name} must start with "\`${name}\` (capability \`<capability>\`): " (${SOURCE})`);
  }
  return { capability: match[2] ?? '', body: match[3] ?? '' };
}

/** The entry points of `EntryPoints`, each checked against the capability map and documented. */
function readEntryPoints(types: TypeProgram, map: CapabilityMap): EntryPoint[] {
  const { checker } = types;
  const file = sourceFileOf(types, 'entry-points.d.ts');
  const declaration = findDeclaration(file, 'EntryPoints');
  if (!ts.isInterfaceDeclaration(declaration)) throw new GenError('EntryPoints must be an interface');
  const capabilityOf = new Map<string, { capability: string; required: boolean }>();
  for (const capability of map.capabilities) {
    for (const name of capability.required) capabilityOf.set(name, { capability: capability.name, required: true });
    for (const name of capability.optional) capabilityOf.set(name, { capability: capability.name, required: false });
  }
  const names: string[] = [];
  const result = declaration.members.map((member): EntryPoint => {
    if (!ts.isMethodSignature(member)) throw new GenError(`EntryPoints has a member that is not a method (${nodeText(member, file, true)})`);
    const name = member.name.getText(file);
    names.push(name);
    const symbol = checker.getSymbolAtLocation(member.name);
    const doc = symbol === undefined ? undefined : docOfSymbol(checker, symbol, name);
    if (doc === undefined || doc.text === '') throw new GenError(`entry point ${name} has no doc comment: add one to ${SOURCE}`);
    checkTags(doc, name, 'the entry-point page');
    const gate = capabilityOf.get(name);
    if (gate === undefined) throw new GenError(`entry point ${name} is not in the capability map (CapabilityEntryPoints, ${SOURCE})`);
    const lead = splitLead(name, doc.text);
    if (lead.capability !== gate.capability) {
      throw new GenError(`the doc comment of ${name} says capability \`${lead.capability}\`, but the capability map says \`${gate.capability}\``);
    }
    const signature = checker.getSignatureFromDeclaration(member);
    if (signature === undefined) throw new GenError(`entry point ${name} has no signature`);
    const paramTags = new Map(
      doc.tags
        .filter((tag) => tag.name === 'param')
        .map((tag) => {
          const match = /^(\S+)\s*(.*)$/s.exec(tag.text);
          return [match?.[1] ?? tag.text, match?.[2] ?? ''] as const;
        }),
    );
    const args = member.parameters.map((parameter): Argument => {
      const argName = parameter.name.getText(file);
      if (parameter.type === undefined) throw new GenError(`argument ${argName} of ${name} has no type`);
      let description = paramTags.get(argName) ?? '';
      if (description === '') {
        // Without a @param tag the argument takes the first sentence of the doc comment of its named type.
        for (const named of referencedTypes(types, [parameter.type], new Set())) {
          const namedSymbol = checker.getSymbolAtLocation(named.name);
          const namedDoc = namedSymbol === undefined ? undefined : docOfSymbol(checker, namedSymbol, named.name.text);
          if (namedDoc !== undefined && namedDoc.text !== '') {
            description = firstSentence(firstParagraph(namedDoc));
            break;
          }
        }
      }
      if (description === '') throw new GenError(`argument ${argName} of ${name} has no description: add "@param ${argName} ..." to its doc comment in ${SOURCE}`);
      return { name: argName, typeText: nodeText(parameter.type, file, true), node: parameter.type, description };
    });
    for (const tagged of paramTags.keys()) {
      if (!args.some((arg) => arg.name === tagged)) throw new GenError(`the doc comment of ${name} documents the unknown argument ${tagged}`);
    }
    const returnType = member.type;
    if (returnType === undefined || !ts.isTypeReferenceNode(returnType) || returnType.typeName.getText(file) !== 'Promise') {
      throw new GenError(`entry point ${name} must return a Promise`);
    }
    const resultNode = returnType.typeArguments?.[0];
    if (resultNode === undefined) throw new GenError(`entry point ${name} has no result type`);
    return {
      name,
      capability: gate.capability,
      required: gate.required,
      doc,
      body: lead.body,
      signature: signatureText(checker, signature, name, member),
      args,
      resultText: nodeText(resultNode, file, true),
      resultNode,
    };
  });
  for (const name of capabilityOf.keys()) {
    if (!names.includes(name)) throw new GenError(`the capability map names ${name}, which is not an entry point of EntryPoints`);
  }
  return result;
}

/** The codes of `PluginErrorCode`, from host.d.ts. */
function errorCodes(types: TypeProgram): string[] {
  const declaration = findDeclaration(sourceFileOf(types, 'host.d.ts'), 'PluginErrorCode');
  return literalNames(types.checker.getTypeAtLocation(declaration), 'PluginErrorCode');
}

const isStringUnion = (node: ts.TypeNode): boolean => {
  const parts = ts.isUnionTypeNode(node) ? node.types : [node];
  return parts.every((part) => ts.isLiteralTypeNode(part) && ts.isStringLiteral(part.literal));
};

const literalValues = (node: ts.TypeNode): string[] =>
  (ts.isUnionTypeNode(node) ? node.types : [node]).map((part) => (ts.isLiteralTypeNode(part) && ts.isStringLiteral(part.literal) ? part.literal.text : ''));

/** The names of the types a type expression refers to, in order of first use. */
function typeNames(node: ts.Node): string[] {
  const found: string[] = [];
  const visit = (child: ts.Node): void => {
    if (ts.isTypeReferenceNode(child)) {
      const name = child.typeName.getText();
      if (!found.includes(name)) found.push(name);
    }
    ts.forEachChild(child, visit);
  };
  visit(node);
  return found;
}

const upperFirst = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

const seconds = (ms: number): string => (ms % 1000 === 0 ? `${ms / 1000} seconds` : `${ms} milliseconds`);

class Renderer {
  constructor(
    private readonly types: TypeProgram,
    private readonly limits: Limits,
    private readonly deadlines: CallDeadlines,
    /** The shapes the page renders, by name. */
    private readonly shapes: ReadonlySet<string>,
  ) {}

  private link(name: string): string {
    return `[${code(name)}](#${anchor(name)})`;
  }

  /** A type as code, followed by links to the shapes it names. */
  typeCell(typeText: string, node: ts.Node): string {
    const links = typeNames(node).filter((name) => this.shapes.has(name));
    if (links.length === 0) return code(typeText);
    const [only] = links;
    return links.length === 1 && only === typeText ? this.link(typeText) : `${code(typeText)} (${links.map((name) => this.link(name)).join(', ')})`;
  }

  private limitNames(texts: readonly string[], context: string): string[] {
    const names: string[] = [];
    for (const text of texts) for (const name of limitsNamedIn(text, this.limits, context)) if (!names.includes(name)) names.push(name);
    return names;
  }

  private limitText(name: string): string {
    return `${code(name)}: ${formatLimit(name, this.limits.values.get(name) ?? 0)}`;
  }

  private limitBlock(texts: readonly string[], context: string): string {
    const names = this.limitNames(texts, context);
    if (names.length === 0) return '';
    return ['Limits named above, from `policy/limits.json`:', '', ...names.map((name) => `- ${this.limitText(name)}`)].join('\n');
  }

  private deadline(name: string): string {
    const own = this.deadlines.byEntryPoint.get(name);
    return own === undefined
      ? `Deadline: ${seconds(this.deadlines.defaultMs)} (${code('pluginCallDeadlineMs')}).`
      : `Deadline: ${seconds(own)} (${code('pluginCallDeadlinesMs')}).`;
  }

  entryPoint(entry: EntryPoint): string[] {
    const blocks: string[] = [`### ${code(entry.name)}`];
    blocks.push(`${entry.required ? 'Required' : 'Optional'} for the capability ${code(entry.capability)}.`);
    blocks.push(upperFirst(entry.body));
    blocks.push(fence('ts illustrative', [entry.signature]));
    if (entry.args.length === 0) blocks.push('Arguments: none.');
    else {
      blocks.push('Arguments:');
      blocks.push(table(['Name', 'Type', 'Description'], entry.args.map((arg) => [code(arg.name), this.typeCell(arg.typeText, arg.node), arg.description])));
    }
    const returns = entry.doc.tags.filter((tag) => tag.name === 'returns').map((tag) => tag.text);
    blocks.push(`Result: ${this.typeCell(entry.resultText, entry.resultNode)}.${returns.length === 0 ? '' : ` ${returns.join(' ')}`}`);
    const throws = entry.doc.tags.filter((tag) => tag.name === 'throws').map((tag) => `- ${tag.text}`);
    blocks.push(
      [
        'Errors:',
        '',
        ...throws,
        `- Any of the error codes of [\`host.PluginError\`](${HOST_PAGE}#${anchor('host.PluginError')}) may be thrown. Any other thrown value is a fault with reason \`exception\`.`,
      ].join('\n'),
    );
    blocks.push(this.deadline(entry.name));
    for (const tag of entry.doc.tags.filter((t) => t.name === 'deprecated')) blocks.push(`Deprecated: ${tag.text}`);
    for (const tag of entry.doc.tags.filter((t) => t.name === 'since')) blocks.push(`Since API ${tag.text}.`);
    const argumentTexts = entry.args.map((arg) => arg.description);
    blocks.push(this.limitBlock([allText(entry.doc), ...argumentTexts], entry.name));
    return blocks;
  }

  fieldRows(fields: readonly Field[], context: string): string[][] {
    return fields.map((field) => {
      const limits = this.limitNames([allText(field.doc)], `${context}.${field.name}`).map((name) => this.limitText(name));
      return [
        code(field.name),
        this.typeCell(field.typeText, field.type),
        field.optional ? 'optional' : 'required',
        field.doc.text.replace(/\n\n/g, ' '),
        limits.join('; '),
      ];
    });
  }

  shape(declaration: NamedType, source: string): string[] {
    const { checker } = this.types;
    const name = declaration.name.text;
    const symbol = checker.getSymbolAtLocation(declaration.name);
    const doc = symbol === undefined ? undefined : docOfSymbol(checker, symbol, name);
    if (doc === undefined || doc.text === '') throw new GenError(`${name} has no doc comment: add one to ${source}`);
    checkTags(doc, name, 'the entry-point page');
    const file = declaration.getSourceFile();
    const blocks: string[] = [`### ${code(name)}`, doc.text];
    const texts = [allText(doc)];
    if (ts.isInterfaceDeclaration(declaration) && declaration.members.some((member) => ts.isIndexSignatureDeclaration(member))) {
      // A map of names to values has no fields to tabulate: its declaration says it all.
      blocks.push(fence('ts illustrative', [nodeText(declaration, file, false)]));
    } else if (ts.isInterfaceDeclaration(declaration)) {
      const parents = declaration.heritageClauses?.flatMap((clause) => clause.types.map((type) => type.expression.getText(file))) ?? [];
      if (parents.length > 0) {
        blocks.push(`Has every field of ${parents.map((parent) => (this.shapes.has(parent) ? this.link(parent) : code(parent))).join(', ')}, and these:`);
      }
      const fields = interfaceFields(this.types, declaration, source, OPTIONAL_WRAPPER);
      if (fields.length > 0) {
        blocks.push(table(['Field', 'Type', 'Required', 'Description', 'Limits'], this.fieldRows(fields, name)));
      }
      for (const field of fields) texts.push(allText(field.doc));
    } else if (isStringUnion(declaration.type)) {
      blocks.push(`The values are ${literalValues(declaration.type).map((value) => code(value)).join(', ')}.`);
    } else {
      blocks.push(fence('ts illustrative', [nodeText(declaration, file, false)]));
    }
    const limitBlock = this.limitBlock(texts, name);
    return limitBlock === '' ? blocks : [...blocks, limitBlock];
  }
}

/** Every heading of the generated page must give a different id, or a link within the page would be ambiguous. */
function checkAnchors(text: string): void {
  const seen = new Set<string>();
  for (const line of text.split('\n')) {
    const match = /^#{2,6} (.+)$/.exec(line);
    if (match === null) continue;
    const id = anchor(match[1] ?? '');
    if (seen.has(id)) throw new GenError(`two headings of the page give the id "${id}"`);
    seen.add(id);
  }
}

const linkList = (names: readonly string[]): string => (names.length === 0 ? 'none' : names.map((name) => `[${code(name)}](#${anchor(name)})`).join(', '));

/** The names of the entry points of `EntryPoints`, each checked against the capability map. */
export function entryPointNames(layout: Layout): string[] {
  const types = loadTypeProgram(layout);
  return readEntryPoints(types, readCapabilityMap(types)).map((entry) => entry.name);
}

/** Builds the page text. Exported for tests; the generator below is the one the CLI runs. */
export function generateEntryPointsPage(layout: Layout): string {
  const limits = loadLimits(layout);
  const deadlines = loadCallDeadlines(layout);
  const types = loadTypeProgram(layout);
  const version = apiVersionOf(types);
  const map = readCapabilityMap(types);
  const entries = readEntryPoints(types, map);
  const epFile = sourceFileOf(types, 'entry-points.d.ts');
  const contractsFile = sourceFileOf(types, 'contracts.d.ts');

  // The shapes: every named type the signatures reach, but not the `Optional` wrapper (the field tables say "optional").
  const entryDeclaration = findDeclaration(epFile, 'EntryPoints');
  const roots = (ts.isInterfaceDeclaration(entryDeclaration) ? entryDeclaration.members : []).flatMap((member) =>
    ts.isMethodSignature(member) ? [...member.parameters, ...(member.type === undefined ? [] : [member.type])] : [],
  );
  const wrapper = findDeclaration(contractsFile, OPTIONAL_WRAPPER);
  const reached = referencedTypes(types, roots, new Set([wrapper]));
  // Arguments first (declared in entry-points.d.ts), then the data shapes in the order of contracts.d.ts.
  const shapes = [...reached.filter((d) => d.getSourceFile() === epFile), ...reached.filter((d) => d.getSourceFile() !== epFile)];
  const shapeNames = new Set(shapes.map((declaration) => declaration.name.text));
  const sourceOf = (declaration: NamedType): string => (declaration.getSourceFile() === epFile ? SOURCE_IN_SDK : CONTRACTS_IN_SDK);

  const renderer = new Renderer(types, limits, deadlines, shapeNames);
  const codes = errorCodes(types);
  const entryByName = new Map(entries.map((entry) => [entry.name, entry]));
  const required = new Set(map.capabilities.flatMap((c) => c.required));

  const overview = entries.map((entry) => [
    `[${code(entry.name)}](#${anchor(entry.name)})`,
    code(entry.capability),
    upperFirst(firstSentence(entry.body)),
  ]);
  const capabilityRows = map.capabilities.map((capability) => [
    code(capability.name),
    linkList(capability.required),
    linkList(capability.optional),
  ]);
  const later = map.since.filter((minor) => minor.entryPoints.length > 0);
  const laterBlock =
    later.length === 0
      ? `Host API ${version} adds no optional entry points beyond these.`
      : table(
          ['API minor', 'Optional entry points it adds'],
          later.map((minor) => [code(minor.version), linkList(minor.entryPoints.filter((name) => entryByName.has(name)))]),
        );

  const blocks: string[] = [
    frontMatter('Entry points reference', version),
    '# Entry points reference',
    generatedNotice(SOURCE, 'docs:gen:entry-points'),
    `An entry point is an exported async function that the host calls. This page lists every entry point of host API ${version}: the capability that requires it, its arguments and result, the errors it should throw, its deadline and its limits. It then lists the data shapes the arguments and results use, field by field.`,
    'You export an entry point from `definePlugin`. The types require every entry point of a capability you declare, and refuse an entry point of a capability you did not declare. The signatures below are the declarations you compile against. The limits come from `policy/limits.json`.',
    '## Entry points',
    table(['Entry point', 'Capability', 'Summary'], overview),
    '## Capabilities',
    `A plugin declares capabilities in its manifest. A capability requires the entry points listed for it. The host calls only the entry points of the capabilities the plugin declares and the user has not disabled.`,
    table(['Capability', 'Required entry points', 'Optional entry points'], capabilityRows),
    laterBlock,
    '## Errors',
    `An entry point reports a failure with \`throw host.PluginError(code, message)\`. The codes are ${codes.map((c) => code(c)).join(', ')}. The sections below name the codes each entry point should give. See [\`host.PluginError\`](${HOST_PAGE}#${anchor('host.PluginError')}) for the constructor, the reasons and the retry options. The [error code reference](errors.md#run-time-error-codes) says what the host does for each code.`,
    '## Entry point reference',
    ...entries.flatMap((entry) => renderer.entryPoint(entry)),
    '## Data shapes',
    `The host checks every result. An invalid required field rejects the whole result; an invalid optional field is dropped and logged. A field marked optional may be left out, \`undefined\` or \`null\`. The types in \`host.d.ts\` that these shapes use (for example the error codes) are on the [host API page](${HOST_PAGE}#${anchor('Types')}).`,
    ...shapes.flatMap((declaration) => renderer.shape(declaration, sourceOf(declaration))),
  ];
  const text = page(blocks);

  // The guard: every entry point has its section, and every capability of the table names a rendered entry point.
  for (const entry of entries) {
    if (!text.includes(`\n### ${code(entry.name)}\n`)) throw new GenError(`entry point ${entry.name} is not rendered in the page (${SOURCE_IN_SDK})`);
  }
  for (const name of required) if (!entryByName.has(name)) throw new GenError(`entry point ${name} of the capability map is not rendered`);
  checkAnchors(text);
  return text;
}

export const entryPointsGenerator: Generator = {
  script: 'docs:gen:entry-points',
  page: 'reference/entry-points.md',
  generate: generateEntryPointsPage,
};

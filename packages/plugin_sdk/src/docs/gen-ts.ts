// TypeScript compiler API plumbing for the reference generators: a program over the SDK's `types/`, declarations
// by name, doc comments and tags, signatures as text, and the named types a declaration refers to.
import { join } from 'node:path';
import ts from 'typescript';
import { GenError } from './gen-core.js';
import { SDK_DIR } from './gen-limits.js';
import type { Layout } from './paths.js';

export interface TypeProgram {
  readonly program: ts.Program;
  readonly checker: ts.TypeChecker;
  /** The folder of the SDK's `.d.ts` files. */
  readonly typesDir: string;
}

/** A file that exists only inside the program, next to the real types (a probe type the generator asks about). */
export interface VirtualFile {
  readonly name: string;
  readonly text: string;
}

const OPTIONS: ts.CompilerOptions = {
  target: ts.ScriptTarget.ES2022,
  lib: ['lib.es2022.d.ts'],
  module: ts.ModuleKind.ESNext,
  moduleResolution: ts.ModuleResolutionKind.Bundler,
  types: [],
  strict: true,
  noEmit: true,
  skipLibCheck: false,
};

/**
 * Loads `types/index.d.ts` of the SDK in the repository of `layout` as one program, plus the virtual files. Fails
 * with a `GenError` when the types do not compile, so a page is never made from broken declarations.
 */
export function loadTypeProgram(layout: Layout, virtualFiles: readonly VirtualFile[] = []): TypeProgram {
  const typesDir = join(layout.repoRoot, SDK_DIR, 'types');
  const virtual = new Map(virtualFiles.map((file) => [join(typesDir, file.name), file.text]));
  const host = ts.createCompilerHost(OPTIONS);
  const { getSourceFile, fileExists, readFile } = host;
  host.fileExists = (name) => virtual.has(name) || fileExists.call(host, name);
  host.readFile = (name) => virtual.get(name) ?? readFile.call(host, name);
  host.getSourceFile = (name, languageVersion, onError, shouldCreate) => {
    const text = virtual.get(name);
    return text === undefined
      ? getSourceFile.call(host, name, languageVersion, onError, shouldCreate)
      : ts.createSourceFile(name, text, languageVersion, true);
  };
  const index = join(typesDir, 'index.d.ts');
  if (!host.fileExists(index)) throw new GenError(`${join(SDK_DIR, 'types', 'index.d.ts')} not found`);
  const program = ts.createProgram({ rootNames: [index, ...virtual.keys()], options: OPTIONS, host });
  const ours = program.getSourceFiles().filter((file) => file.fileName.startsWith(typesDir));
  const problems = ours.flatMap((file) => [...program.getSyntacticDiagnostics(file), ...program.getSemanticDiagnostics(file)]);
  const first = problems[0];
  if (first !== undefined && first.file !== undefined) {
    const { line } = first.file.getLineAndCharacterOfPosition(first.start ?? 0);
    throw new GenError(
      `${join(SDK_DIR, 'types', first.file.fileName.slice(typesDir.length + 1))}:${line + 1}: ${ts.flattenDiagnosticMessageText(first.messageText, ' ')}`,
    );
  }
  return { program, checker: program.getTypeChecker(), typesDir };
}

export function sourceFileOf(types: TypeProgram, name: string): ts.SourceFile {
  const file = types.program.getSourceFile(join(types.typesDir, name));
  if (file === undefined) throw new GenError(`types/${name} is not part of the program`);
  return file;
}

/** The top-level interface or type alias called `name` in a types file. */
export function findDeclaration(file: ts.SourceFile, name: string): ts.InterfaceDeclaration | ts.TypeAliasDeclaration {
  for (const statement of file.statements) {
    if ((ts.isInterfaceDeclaration(statement) || ts.isTypeAliasDeclaration(statement)) && statement.name.text === name) return statement;
  }
  throw new GenError(`types/${file.fileName.split('/').pop() ?? ''} declares no ${name}`);
}

// ---------------------------------------------------------------------------
// Doc comments.

export interface DocTag {
  readonly name: string;
  readonly text: string;
}

export interface Doc {
  /** The comment text; paragraphs are separated by a blank line, wrapped lines are joined. Empty when absent. */
  readonly text: string;
  readonly tags: readonly DocTag[];
}

export const EMPTY_DOC: Doc = { text: '', tags: [] };

/** Joins the wrapped lines of each paragraph of a doc comment. A code fence in a comment is refused. */
export function normaliseDocText(text: string, context: string): string {
  if (text.includes('```')) throw new GenError(`the doc comment of ${context} has a code fence; the generated page cannot carry it`);
  return text
    .split(/\n\s*\n/)
    .map((paragraph) => paragraph.replace(/\s*\n\s*/g, ' ').trim())
    .filter((paragraph) => paragraph !== '')
    .join('\n\n');
}

function docFrom(parts: ts.SymbolDisplayPart[], tags: ts.JSDocTagInfo[], context: string): Doc {
  return {
    text: normaliseDocText(ts.displayPartsToString(parts), context),
    tags: tags.map((tag) => ({ name: tag.name, text: ts.displayPartsToString(tag.text ?? []).replace(/\s*\n\s*/g, ' ').trim() })),
  };
}

export function docOfSymbol(checker: ts.TypeChecker, symbol: ts.Symbol, context: string): Doc {
  return docFrom(symbol.getDocumentationComment(checker), symbol.getJsDocTags(checker), context);
}

export function docOfSignature(checker: ts.TypeChecker, signature: ts.Signature, context: string): Doc {
  return docFrom(signature.getDocumentationComment(checker), signature.getJsDocTags(), context);
}

// ---------------------------------------------------------------------------
// Signatures.

const SIGNATURE_FLAGS = ts.TypeFormatFlags.NoTruncation | ts.TypeFormatFlags.UseSingleQuotesForStringLiteralType;

/** A signature as the compiler prints it, after `prefix`: `fetch(url: string): Promise<...>`. */
export function signatureText(checker: ts.TypeChecker, signature: ts.Signature, prefix: string, enclosing: ts.Node): string {
  return `${prefix}${checker.signatureToString(signature, enclosing, SIGNATURE_FLAGS)}`;
}

/** A type as the compiler prints it. */
export function typeText(checker: ts.TypeChecker, type: ts.Type, enclosing: ts.Node): string {
  return checker.typeToString(type, enclosing, SIGNATURE_FLAGS);
}

const printer = ts.createPrinter({ removeComments: true, omitTrailingSemicolon: false });

/** A node printed by the compiler's printer without comments, on one line, with no `export` and no trailing `;`. */
export function nodeText(node: ts.Node, file: ts.SourceFile, inline: boolean): string {
  const text = printer.printNode(ts.EmitHint.Unspecified, node, file).replace(/^export\s+/, '').replace(/^declare\s+/, '');
  return inline ? text.replace(/\s+/g, ' ').replace(/;$/, '').trim() : text;
}

// ---------------------------------------------------------------------------
// Types a declaration refers to.

/** An exported interface or type alias of the types folder. */
export type NamedType = ts.InterfaceDeclaration | ts.TypeAliasDeclaration;

/**
 * The named types (exported interfaces and type aliases of the types folder) that `roots` refer to, directly or
 * through each other, in source order. `exclude` names declarations that are not wanted (for example the ones the
 * page already renders in another form); their own references are not followed.
 */
export function referencedTypes(
  types: TypeProgram,
  roots: readonly ts.Node[],
  exclude: ReadonlySet<ts.Node>,
): NamedType[] {
  const found = new Set<NamedType>();
  const visit = (node: ts.Node): void => {
    let name: ts.Node | undefined;
    if (ts.isTypeReferenceNode(node)) name = node.typeName;
    else if (ts.isExpressionWithTypeArguments(node)) name = node.expression;
    if (name !== undefined) {
      let symbol = types.checker.getSymbolAtLocation(name);
      if (symbol !== undefined && symbol.flags & ts.SymbolFlags.Alias) symbol = types.checker.getAliasedSymbol(symbol);
      for (const declaration of symbol?.declarations ?? []) {
        if (
          (ts.isInterfaceDeclaration(declaration) || ts.isTypeAliasDeclaration(declaration)) &&
          declaration.getSourceFile().fileName.startsWith(types.typesDir) &&
          ts.getCombinedModifierFlags(declaration) & ts.ModifierFlags.Export &&
          !exclude.has(declaration) &&
          !found.has(declaration)
        ) {
          found.add(declaration);
          visit(declaration);
        }
      }
    }
    ts.forEachChild(node, visit);
  };
  roots.forEach(visit);
  return [...found].sort(
    (a, b) => a.getSourceFile().fileName.localeCompare(b.getSourceFile().fileName) || a.pos - b.pos,
  );
}

// ---------------------------------------------------------------------------
// Helpers shared by the pages that render doc comments.

/** The first paragraph of a doc comment. */
export const firstParagraph = (doc: Doc): string => doc.text.split('\n\n')[0] ?? '';

/** The first sentence of a text. */
export function firstSentence(text: string): string {
  const match = /^.*?[.!?](?=\s+[A-Z`]|$)/s.exec(text);
  return match?.[0] ?? text;
}

/** The text of a doc comment and of every tag as one string, for the scan for limit names. */
export const allText = (doc: Doc): string => [doc.text, ...doc.tags.map((tag) => tag.text)].join('\n');

/** The tags a doc comment may carry on the host API page. */
const KNOWN_TAGS = new Set(['param', 'returns', 'throws', 'deprecated', 'since']);

/** Refuses a tag the page would drop silently. `pageName` is how the message names the page, such as `the host API page`. */
export function checkTags(doc: Doc, context: string, pageName: string): void {
  for (const tag of doc.tags) {
    if (!KNOWN_TAGS.has(tag.name)) throw new GenError(`the doc comment of ${context} has the tag @${tag.name}, which ${pageName} does not render`);
  }
}

/** The highest API minor the types declare: the largest key of `ApiMinorsUpTo` in host.d.ts. */
export function apiVersionOf(types: TypeProgram): string {
  const hostFile = sourceFileOf(types, 'host.d.ts');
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

/** One property of an interface, as a table of fields shows it. */
export interface Field {
  readonly name: string;
  /** True for `name?: T` and for a type wrapped in `Optional<...>` (which `unwrap` removes from `type`). */
  readonly optional: boolean;
  /** The type as written, with an `Optional<T>` wrapper replaced by `T`. */
  readonly type: ts.TypeNode;
  readonly typeText: string;
  readonly doc: Doc;
}

/**
 * The own properties of an interface, in source order. A property without a doc comment fails with `GenError`
 * naming `Interface.field` and the file to fix. `optionalWrapper` names a generic alias (such as `Optional`)
 * whose use marks a field optional.
 */
export function interfaceFields(
  types: TypeProgram,
  declaration: ts.InterfaceDeclaration,
  source: string,
  optionalWrapper: string,
): Field[] {
  const file = declaration.getSourceFile();
  return declaration.members.flatMap((member): Field[] => {
    if (!ts.isPropertySignature(member) || member.type === undefined) {
      throw new GenError(`${declaration.name.text} has a member that is not a plain property (${nodeText(member, file, true)}); the page cannot render it`);
    }
    const name = member.name.getText(file);
    const context = `${declaration.name.text}.${name}`;
    const symbol = types.checker.getSymbolAtLocation(member.name);
    const doc = symbol === undefined ? EMPTY_DOC : docOfSymbol(types.checker, symbol, context);
    if (doc.text === '') throw new GenError(`${context} has no doc comment: add one to ${source}`);
    let type = member.type;
    let optional = member.questionToken !== undefined;
    if (ts.isTypeReferenceNode(type) && type.typeName.getText(file) === optionalWrapper && type.typeArguments?.length === 1) {
      optional = true;
      type = type.typeArguments[0] ?? type;
    }
    return [{ name, optional, type, typeText: nodeText(type, file, true), doc }];
  });
}

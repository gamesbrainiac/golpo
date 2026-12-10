// The error code reference page (`reference/errors.md`), generated from the sources of the error codes.
//
// Two families of codes, each from its own source of truth (nothing is typed into this file):
//
// - Run-time codes (`PluginError`): the codes, the reasons of each code and the reasons a plugin may set come from
//   `types/host.d.ts` (read with the compiler: `PluginErrorCode`, `PluginErrorReasons` and the overloads of
//   `PluginErrorConstructor`). What the host does for each code, and what each host reason means, comes from section
//   5 of the app's API document (`packages/golpo_plugin_host/doc/host-api-v1.md`, tables 5.2 and 5.4, which
//   `tool/check_api_doc.dart` keeps equal to the app and `test/host-types-drift.test.ts` keeps equal to the types).
//   A code or reason of the types without a row there, or a row without a code, stops generation.
// - Validation codes (`golpo-plugin validate`, `pack`, `verify` and the app's installer): the codes and the app's
//   message come from `ERROR_CODES` in `src/manifest/errors.ts`, the problems of a network entry from
//   `PATTERN_PROBLEMS` in `src/manifest/allowlist.ts` (both read as syntax trees, so a copy of the sources in a
//   temporary folder is a complete input), and the meaning and the fix from `src/manifest/error-help.json`. A code
//   without an entry there, or an entry without a code, stops generation.
//
// The troubleshooting check (`check-troubleshooting.ts`) reads the same catalogue.
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import ts from 'typescript';
import { type Generator, GenError, anchor, code, frontMatter, generatedNotice, page, table } from './gen-core.js';
import {
  type Doc,
  allText,
  apiVersionOf,
  docOfSymbol,
  findDeclaration,
  loadTypeProgram,
  sourceFileOf,
} from './gen-ts.js';
import { SDK_DIR, formatLimit, limitsNamedIn, loadLimits } from './gen-limits.js';
import type { Layout } from './paths.js';

const SOURCE = 'packages/plugin_sdk/types/host.d.ts';
const APP_DOC = join('packages', 'golpo_plugin_host', 'doc', 'host-api-v1.md');
const ERRORS_TS = join(SDK_DIR, 'src', 'manifest', 'errors.ts');
const ALLOWLIST_TS = join(SDK_DIR, 'src', 'manifest', 'allowlist.ts');
const HELP_JSON = join(SDK_DIR, 'src', 'manifest', 'error-help.json');
const HOST_PAGE = 'host-api.md';

// ---------------------------------------------------------------------------
// The catalogue: everything the page and the troubleshooting check know about the codes.

export interface RuntimeReason {
  readonly name: string;
  /** True when a plugin's own error keeps this reason (the constructor accepts it). */
  readonly pluginMay: boolean;
  readonly meaning: string;
}

export interface RuntimeCode {
  readonly name: string;
  /** What the host does when a plugin throws or receives this code (document section 5.2). */
  readonly behaviour: string;
  /** The reasons of the code, in the order of the types. */
  readonly reasons: readonly RuntimeReason[];
  /** True when the constructor takes `retryAfterSeconds` for this code. */
  readonly retryHint: boolean;
}

export interface ValidationCode {
  readonly name: string;
  /** The app's message (`ERROR_CODES`). */
  readonly message: string;
  readonly meaning: string;
  readonly fix: string;
}

export interface ErrorCatalogue {
  readonly version: string;
  readonly runtime: readonly RuntimeCode[];
  readonly validation: readonly ValidationCode[];
  /** The problems of a rejected network entry (`manifest.invalid-permission`), with their text. */
  readonly problems: readonly { readonly name: string; readonly text: string }[];
  readonly docs: {
    readonly constructor: Doc;
    readonly retryError: Doc;
    readonly retryOption: Doc;
  };
}

// ---- the types

function stringLiterals(node: ts.TypeNode, context: string): string[] {
  const parts = ts.isUnionTypeNode(node) ? node.types : [node];
  return parts.map((part) => {
    if (ts.isLiteralTypeNode(part) && ts.isStringLiteral(part.literal)) return part.literal.text;
    throw new GenError(`${context} is not a union of string literals; the error reference cannot list it`);
  });
}

function typeLiterals(checker: ts.TypeChecker, type: ts.Type): string[] {
  const parts = type.isUnion() ? type.types : [type];
  return parts.filter((part) => part.isStringLiteral()).map((part) => (part as ts.StringLiteralType).value);
}

interface TypeCodes {
  readonly codes: readonly string[];
  readonly reasons: ReadonlyMap<string, readonly string[]>;
  readonly reasonDocs: ReadonlyMap<string, Doc>;
  readonly pluginReasons: ReadonlyMap<string, readonly string[]>;
  readonly retry: ReadonlySet<string>;
  readonly constructorDoc: Doc;
  readonly retryErrorDoc: Doc;
  readonly retryOptionDoc: Doc;
  readonly version: string;
}

function readTypes(layout: Layout): TypeCodes {
  const types = loadTypeProgram(layout);
  const { checker } = types;
  const file = sourceFileOf(types, 'host.d.ts');
  const aliasOf = (name: string): ts.TypeAliasDeclaration => {
    const found = findDeclaration(file, name);
    if (!ts.isTypeAliasDeclaration(found)) throw new GenError(`${name} in ${SOURCE} is not a type alias`);
    return found;
  };
  const docOf = (node: { readonly name: ts.Node }, context: string): Doc => {
    const symbol = checker.getSymbolAtLocation(node.name);
    return symbol === undefined ? { text: '', tags: [] } : docOfSymbol(checker, symbol, context);
  };

  const codes = stringLiterals(aliasOf('PluginErrorCode').type, 'PluginErrorCode');

  const reasonsInterface = findDeclaration(file, 'PluginErrorReasons');
  if (!ts.isInterfaceDeclaration(reasonsInterface)) throw new GenError(`PluginErrorReasons in ${SOURCE} is not an interface`);
  const reasons = new Map<string, string[]>();
  const reasonDocs = new Map<string, Doc>();
  for (const member of reasonsInterface.members) {
    if (!ts.isPropertySignature(member) || member.type === undefined) throw new GenError('PluginErrorReasons has a member that is not a property');
    const name = ts.isStringLiteral(member.name) ? member.name.text : member.name.getText(file);
    if (!ts.isTypeReferenceNode(member.type)) throw new GenError(`PluginErrorReasons.${name} is not a named type`);
    const reasonType = aliasOf(member.type.typeName.getText(file));
    reasons.set(name, stringLiterals(reasonType.type, member.type.typeName.getText(file)));
    reasonDocs.set(name, docOf(reasonType, `the reasons of ${name}`));
  }
  for (const name of codes) if (!reasons.has(name)) throw new GenError(`PluginErrorReasons in ${SOURCE} has no entry for the code ${name}`);
  for (const name of reasons.keys()) if (!codes.includes(name)) throw new GenError(`PluginErrorReasons in ${SOURCE} names ${name}, which is not in PluginErrorCode`);

  // The constructor's overloads say which reasons a plugin may set and which codes take a retry hint.
  const constructorDeclaration = findDeclaration(file, 'PluginErrorConstructor');
  const constructorType = checker.getTypeAtLocation(constructorDeclaration);
  const read = (signatures: readonly ts.Signature[]): { reasons: Map<string, string[]>; retry: Set<string> } => {
    const out = { reasons: new Map<string, string[]>(), retry: new Set<string>() };
    for (const signature of signatures) {
      const [codeParameter, , optionsParameter] = signature.getParameters();
      if (codeParameter === undefined || optionsParameter === undefined) throw new GenError('an overload of PluginErrorConstructor lacks the code or options parameter');
      const [codeName] = typeLiterals(checker, checker.getTypeOfSymbolAtLocation(codeParameter, file));
      if (codeName === undefined) throw new GenError('an overload of PluginErrorConstructor does not take a literal code');
      const options = checker.getNonNullableType(checker.getTypeOfSymbolAtLocation(optionsParameter, file));
      const reasonSymbol = options.getProperty('reason');
      const found = reasonSymbol === undefined ? [] : typeLiterals(checker, checker.getNonNullableType(checker.getTypeOfSymbolAtLocation(reasonSymbol, file)));
      const retrySymbol = options.getProperty('retryAfterSeconds');
      if (retrySymbol !== undefined) {
        const retryType = checker.getNonNullableType(checker.getTypeOfSymbolAtLocation(retrySymbol, file));
        if (retryType.flags & ts.TypeFlags.Number) out.retry.add(codeName);
      }
      out.reasons.set(codeName, [...(out.reasons.get(codeName) ?? []), ...found]);
    }
    return out;
  };
  const made = read(constructorType.getConstructSignatures());
  const called = read(constructorType.getCallSignatures());
  const pluginReasons = new Map<string, string[]>();
  for (const name of codes) {
    const own = made.reasons.get(name);
    if (own === undefined) throw new GenError(`PluginErrorConstructor in ${SOURCE} has no overload for the code ${name}`);
    if (JSON.stringify(own) !== JSON.stringify(called.reasons.get(name)) || made.retry.has(name) !== called.retry.has(name)) {
      throw new GenError(`the call and construct overloads of PluginErrorConstructor in ${SOURCE} differ for the code ${name}`);
    }
    for (const reason of own) {
      if (!(reasons.get(name) ?? []).includes(reason)) throw new GenError(`the constructor accepts the reason ${reason} for ${name}, which is not one of its reasons`);
    }
    pluginReasons.set(name, own);
  }

  const errorInterface = findDeclaration(file, 'PluginError');
  const errorType = checker.getTypeAtLocation(errorInterface);
  const retrySymbol = errorType.getProperty('retryAfterSeconds');
  const optionsInterface = findDeclaration(file, 'PluginErrorRetryOptions');
  const optionSymbol = checker.getTypeAtLocation(optionsInterface).getProperty('retryAfterSeconds');
  if (retrySymbol === undefined || optionSymbol === undefined) throw new GenError(`PluginError or PluginErrorRetryOptions in ${SOURCE} has no retryAfterSeconds`);
  return {
    codes,
    reasons,
    reasonDocs,
    pluginReasons,
    retry: made.retry,
    constructorDoc: docOf(constructorDeclaration, 'PluginErrorConstructor'),
    retryErrorDoc: docOfSymbol(checker, retrySymbol, 'PluginError.retryAfterSeconds'),
    retryOptionDoc: docOfSymbol(checker, optionSymbol, 'PluginErrorRetryOptions.retryAfterSeconds'),
    version: apiVersionOf(types),
  };
}

// ---- the app document

/** The text under a heading, up to the next heading of the same or a higher level. */
function section(doc: string, heading: string): string {
  const lines = doc.split('\n');
  const start = lines.findIndex((line) => line.startsWith(heading));
  if (start < 0) throw new GenError(`${APP_DOC} has no "${heading}"; the error reference reads its section 5`);
  const level = /^#+/.exec(heading)?.[0].length ?? 1;
  let end = lines.length;
  for (let i = start + 1; i < lines.length; i += 1) {
    const match = /^(#+) /.exec(lines[i] ?? '');
    if (match !== null && (match[1]?.length ?? 99) <= level) {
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
      .map((cellText) => cellText.trim());
    if (cells.every((cellText) => /^-+$/.test(cellText))) continue;
    rows.push(cells);
  }
  return rows.slice(1); // the header row
}

const ticks = (text: string): string[] => [...text.matchAll(/`([^`]+)`/g)].map((match) => match[1] ?? '');

interface AppDocument {
  readonly behaviour: ReadonlyMap<string, string>;
  /** Code to reason to meaning, from the tables of 5.4. */
  readonly meanings: ReadonlyMap<string, ReadonlyMap<string, string>>;
}

function readAppDocument(layout: Layout): AppDocument {
  const file = join(layout.repoRoot, APP_DOC);
  if (!existsSync(file)) throw new GenError(`${APP_DOC} not found: the error reference needs the host behaviour of section 5`);
  const doc = readFileSync(file, 'utf8');
  const behaviour = new Map<string, string>();
  for (const [codeCell, text] of tableRows(section(doc, '### 5.2 '))) {
    const [name] = ticks(codeCell ?? '');
    if (name === undefined || text === undefined || text === '') throw new GenError(`${APP_DOC} 5.2 has a row without a code or without behaviour`);
    if (behaviour.has(name)) throw new GenError(`${APP_DOC} 5.2 lists ${name} twice`);
    behaviour.set(name, text);
  }
  const meanings = new Map<string, Map<string, string>>();
  const parts = section(doc, '### 5.4 ').split(/^\*\*`([a-z-]+)`\*\*/m);
  // parts: [before, code, body, code, body, ...]
  for (let i = 1; i < parts.length; i += 2) {
    const name = parts[i] ?? '';
    if (meanings.has(name)) throw new GenError(`${APP_DOC} 5.4 has two sections for ${name}`);
    const byReason = new Map<string, string>();
    for (const [reasonCell, text] of tableRows(parts[i + 1] ?? '')) {
      const [reason] = ticks(reasonCell ?? '');
      if (reason === undefined || text === undefined || text === '') throw new GenError(`${APP_DOC} 5.4 (${name}) has a row without a reason or a meaning`);
      if (byReason.has(reason)) throw new GenError(`${APP_DOC} 5.4 lists ${name} reason ${reason} twice`);
      byReason.set(reason, text);
    }
    meanings.set(name, byReason);
  }
  return { behaviour, meanings };
}

/** A reason without a table row in the document takes its meaning from the doc comment of its type: "`reason` ...: meaning". */
function meaningFromTypes(reason: string, doc: Doc): string | undefined {
  const match = new RegExp(`\`${reason}\`[^:]*:\\s*(.+)$`, 's').exec(doc.text);
  const text = match?.[1]?.trim().replace(/\.$/, '');
  return text === undefined || text === '' ? undefined : `${text.charAt(0).toUpperCase()}${text.slice(1)}`;
}

// ---- the validation sources

interface Pair {
  readonly name: string;
  readonly text: string;
}

/** The string-valued properties of the object literal that initialises `variable` in a source file. */
function objectLiteral(layout: Layout, relative: string, variable: string): Pair[] {
  const path = join(layout.repoRoot, relative);
  if (!existsSync(path)) throw new GenError(`${relative} not found`);
  const source = ts.createSourceFile(path, readFileSync(path, 'utf8'), ts.ScriptTarget.ES2022, true);
  for (const statement of source.statements) {
    if (!ts.isVariableStatement(statement)) continue;
    for (const declaration of statement.declarationList.declarations) {
      if (!ts.isIdentifier(declaration.name) || declaration.name.text !== variable || declaration.initializer === undefined) continue;
      let initializer: ts.Expression = declaration.initializer;
      while (ts.isAsExpression(initializer) || ts.isSatisfiesExpression(initializer) || ts.isParenthesizedExpression(initializer)) initializer = initializer.expression;
      if (!ts.isObjectLiteralExpression(initializer)) throw new GenError(`${variable} in ${relative} is not an object literal`);
      const pairs: Pair[] = [];
      for (const property of initializer.properties) {
        const key = ts.isPropertyAssignment(property) ? property.name : undefined;
        const name = key === undefined ? undefined : ts.isIdentifier(key) || ts.isStringLiteral(key) ? key.text : undefined;
        const value = ts.isPropertyAssignment(property) ? property.initializer : undefined;
        if (name === undefined || value === undefined || !(ts.isStringLiteral(value) || ts.isNoSubstitutionTemplateLiteral(value))) {
          throw new GenError(`${variable} in ${relative} has an entry that is not "name: 'text'"; the error reference cannot read it`);
        }
        if (pairs.some((pair) => pair.name === name)) throw new GenError(`${variable} in ${relative} lists ${name} twice`);
        pairs.push({ name, text: value.text });
      }
      return pairs;
    }
  }
  throw new GenError(`${relative} declares no ${variable}`);
}

function readHelp(layout: Layout): ReadonlyMap<string, { meaning: string; fix: string }> {
  const path = join(layout.repoRoot, HELP_JSON);
  if (!existsSync(path)) throw new GenError(`${HELP_JSON} not found: it holds the meaning and the fix of each validation code`);
  let parsed: unknown;
  try {
    parsed = JSON.parse(readFileSync(path, 'utf8'));
  } catch (error) {
    throw new GenError(`${HELP_JSON} is not valid JSON: ${(error as Error).message}`);
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) throw new GenError(`${HELP_JSON} must be an object keyed by error code`);
  const out = new Map<string, { meaning: string; fix: string }>();
  for (const [name, entry] of Object.entries(parsed)) {
    const { meaning, fix } = (entry ?? {}) as { meaning?: unknown; fix?: unknown };
    if (typeof meaning !== 'string' || meaning.trim() === '' || typeof fix !== 'string' || fix.trim() === '') {
      throw new GenError(`${HELP_JSON}: ${name} needs a non-empty "meaning" and "fix"`);
    }
    out.set(name, { meaning: meaning.trim(), fix: fix.trim() });
  }
  return out;
}

// ---- putting it together

/** Reads every source and cross-checks them. Exported for the troubleshooting check and for tests. */
export function loadErrorCatalogue(layout: Layout): ErrorCatalogue {
  const typeCodes = readTypes(layout);
  const app = readAppDocument(layout);

  for (const name of app.behaviour.keys()) if (!typeCodes.codes.includes(name)) throw new GenError(`${APP_DOC} 5.2 describes ${name}, which is not in PluginErrorCode (${SOURCE})`);
  for (const name of app.meanings.keys()) if (!typeCodes.codes.includes(name)) throw new GenError(`${APP_DOC} 5.4 has a section for ${name}, which is not in PluginErrorCode (${SOURCE})`);

  const runtime = typeCodes.codes.map((name): RuntimeCode => {
    const behaviour = app.behaviour.get(name);
    if (behaviour === undefined) throw new GenError(`the code ${name} has no row in ${APP_DOC} 5.2: add the host behaviour there`);
    const fromDocument = app.meanings.get(name) ?? new Map<string, string>();
    const reasons = typeCodes.reasons.get(name) ?? [];
    const reasonDoc = typeCodes.reasonDocs.get(name) ?? { text: '', tags: [] };
    for (const reason of fromDocument.keys()) {
      if (!reasons.includes(reason)) throw new GenError(`${APP_DOC} 5.4 describes ${name} reason ${reason}, which is not in the types (${SOURCE})`);
    }
    return {
      name,
      behaviour,
      reasons: reasons.map((reason): RuntimeReason => {
        const meaning = fromDocument.get(reason) ?? meaningFromTypes(reason, reasonDoc);
        if (meaning === undefined || meaning === '') throw new GenError(`the reason ${reason} of ${name} has no meaning: add a row to ${APP_DOC} 5.4`);
        return { name: reason, pluginMay: (typeCodes.pluginReasons.get(name) ?? []).includes(reason), meaning };
      }),
      retryHint: typeCodes.retry.has(name),
    };
  });

  const messages = objectLiteral(layout, ERRORS_TS, 'ERROR_CODES');
  const help = readHelp(layout);
  for (const name of help.keys()) if (!messages.some((pair) => pair.name === name)) throw new GenError(`${HELP_JSON} describes ${name}, which is not in ERROR_CODES (${ERRORS_TS})`);
  const validation = messages.map((pair): ValidationCode => {
    const entry = help.get(pair.name);
    if (entry === undefined) throw new GenError(`the validation code ${pair.name} has no entry in ${HELP_JSON}: add its meaning and fix`);
    return { name: pair.name, message: pair.text, ...entry };
  });
  if (validation.length === 0) throw new GenError(`ERROR_CODES in ${ERRORS_TS} is empty`);
  const problems = objectLiteral(layout, ALLOWLIST_TS, 'PATTERN_PROBLEMS');

  return {
    version: typeCodes.version,
    runtime,
    validation,
    problems,
    docs: { constructor: typeCodes.constructorDoc, retryError: typeCodes.retryErrorDoc, retryOption: typeCodes.retryOptionDoc },
  };
}

// ---------------------------------------------------------------------------
// The page.

const minutes = (milliseconds: number): string => (milliseconds % 60_000 === 0 ? `${milliseconds / 60_000} minutes` : `${milliseconds} milliseconds`);

/** The family of a validation code: the part before the dot, such as `manifest`. */
const familyOf = (name: string): string => name.split('.')[0] ?? name;

function reasonList(reasons: readonly string[]): string {
  return reasons.length === 0 ? 'none' : reasons.map((reason) => code(reason)).join(', ');
}

/** Builds the page text. Exported for tests; the generator below is the one the CLI runs. */
export function generateErrorsPage(layout: Layout): string {
  const catalogue = loadErrorCatalogue(layout);
  const limits = loadLimits(layout);
  const limitValue = (name: string): number => {
    const value = limits.values.get(name);
    if (value === undefined) throw new GenError(`limit "${name}" is not in policy/limits.json`);
    return value;
  };
  const retryDocs = [allText(catalogue.docs.retryError), allText(catalogue.docs.retryOption)];
  const retryLimits = [...new Set(retryDocs.flatMap((text) => limitsNamedIn(text, limits, 'the retryAfterSeconds doc comments')))];

  const runtimeRows = catalogue.runtime.map((entry) => {
    const own = entry.reasons.filter((reason) => reason.pluginMay).map((reason) => reason.name);
    return [
      code(entry.name),
      entry.behaviour,
      own.length === 0 ? 'None. The host drops any reason you give.' : reasonList(own),
      entry.retryHint ? 'Honoured.' : 'Ignored.',
    ];
  });

  const whoRows = catalogue.runtime.map((entry) => [
    code(entry.name),
    reasonList(entry.reasons.filter((reason) => reason.pluginMay).map((reason) => reason.name)),
    reasonList(entry.reasons.filter((reason) => !reason.pluginMay).map((reason) => reason.name)),
  ]);

  const perCode = catalogue.runtime.flatMap((entry) => [
    `#### ${code(entry.name)}`,
    entry.behaviour.endsWith('.') ? entry.behaviour : `${entry.behaviour}.`,
    table(
      ['Reason', 'Set by', 'Meaning'],
      entry.reasons.map((reason) => [code(reason.name), reason.pluginMay ? 'Plugin or host' : 'Host only', reason.meaning]),
    ),
  ]);

  const families = [...new Set(catalogue.validation.map((entry) => familyOf(entry.name)))];
  const validationBlocks = families.flatMap((family) => [
    `### Codes that start with ${code(`${family}.`)}`,
    table(
      ['Code', 'Meaning', 'How to fix it', 'What the app tells the user'],
      catalogue.validation.filter((entry) => familyOf(entry.name) === family).map((entry) => [code(entry.name), entry.meaning, entry.fix, entry.message]),
    ),
  ]);

  const faultCodes = catalogue.runtime.filter((entry) => /suspension/i.test(entry.behaviour));
  if (faultCodes.length === 0) throw new GenError('no code of the host API document (5.2) counts toward suspension');
  const suspendAfter = limitValue('pluginFaultSuspendThreshold');
  const faultWindow = limitValue('pluginFaultWindowMs');
  const blocks: string[] = [
    frontMatter('Error code reference', catalogue.version),
    '# Error code reference',
    generatedNotice(SOURCE, 'docs:gen:errors'),
    `The run-time codes come from ${code('types/host.d.ts')} and section 5 of the host API document (${code('packages/golpo_plugin_host/doc/host-api-v1.md')}). The validation codes come from ${code('packages/plugin_sdk/src/manifest/')}.`,
    `This page lists every error code in host API ${catalogue.version}, in two families. Run-time codes are the ${code('code')} of a ${code('host.PluginError')}: your plugin throws them and the host reports them when a host call fails. Validation codes are the codes that ${code('golpo-plugin validate')}, ${code('pack')} and ${code('verify')} and the app's installer report about a plugin package. Each code has its meaning, what the host does and how to fix it. The troubleshooting guide (${code('guides/troubleshooting.md')}) has an entry for each code.`,
    '## Run-time error codes',
    `A plugin reports a failure with ${code('throw host.PluginError(code, message, options)')}. See [${code('host.PluginError')}](${HOST_PAGE}#${anchor('host.PluginError')}) for the constructor and its members. The table shows what the host does for each code. The next sections show which reasons you may set and what each reason means.`,
    '### Codes and host behaviour',
    table(['Code', 'Host behaviour', 'Reasons a plugin may set', `Retry hint (${code('retryAfterSeconds')})`], runtimeRows),
    `The host counts ${faultCodes.map((entry) => code(entry.name)).join(', ')} toward suspension and no other code. It suspends a plugin after ${suspendAfter} faults within ${minutes(faultWindow)} (${code('pluginFaultSuspendThreshold')} and ${code('pluginFaultWindowMs')} in ${code('policy/limits.json')}).`,
    '### Reasons a plugin may set and reasons only the host sets',
    `A ${code('reason')} tells apart the causes of one code. The host keeps a reason on an error that your plugin made only when it is in the second column below. It drops every other reason you give. The host also makes the reasons of the second column itself. The reasons in the third column come only from the host: you see them on an error from a host call, and you may rethrow that error.`,
    table(['Code', 'A plugin may set', 'Only the host sets'], whoRows),
    `The doc comment of the constructor in ${code('types/host.d.ts')} says: ${catalogue.docs.constructor.text}`,
    `This page describes what the host does today. Some plugin specs ask a plugin to throw a reason that the second column does not allow, such as a reason on ${code('rate-limited')} or ${code('network')}. The host does not keep such a reason, so a caller sees the code without it. A thrown ${code('plugin-fault')} is not kept as it is: the host reports a fault with the reason ${code('exception')}. Rely on the code, and on the reasons of the second column.`,
    '### The retry hint',
    `${catalogue.docs.retryOption.text} ${catalogue.docs.retryError.text}`.trim(),
    retryLimits.length === 0
      ? ''
      : ['Limits named above, from `policy/limits.json`:', '', ...retryLimits.map((name) => `- ${code(name)}: ${formatLimit(name, limitValue(name))}`)].join('\n'),
    '### Reasons of each code',
    'Each table lists the reasons of one code. A reason can have the same name under two codes, such as `timeout`; the code decides what it means.',
    ...perCode,
    '## Validation error codes',
    `These codes come from the package check that the SDK and the Golpo app share. ${code('golpo-plugin validate')} prints each problem as ${code('<code>  <field>: <detail>')}. The app shows the message in the last column of the tables. Every code means the plugin is not installed, except ${code('package.signature-unavailable')}, where the check could not run and you may try again.`,
    ...validationBlocks,
    '### Problems of a network entry',
    `${code('manifest.invalid-permission')} names one of these problems for the entry that was refused.`,
    table(['Problem', 'What is wrong with the entry'], catalogue.problems.map((problem) => [code(problem.name), `The entry ${problem.text}.`])),
  ];
  const text = page(blocks);

  // The guard: every code and every reason of the catalogue is a row of the page.
  const rows = (name: string): boolean => text.includes(`\n| ${code(name)} |`);
  for (const entry of catalogue.runtime) {
    if (!rows(entry.name)) throw new GenError(`the code ${entry.name} is not rendered in the page`);
    for (const reason of entry.reasons) if (!text.includes(`\n| ${code(reason.name)} | ${reason.pluginMay ? 'Plugin or host' : 'Host only'} |`)) throw new GenError(`the reason ${reason.name} of ${entry.name} is not rendered in the page`);
  }
  for (const entry of catalogue.validation) if (!rows(entry.name)) throw new GenError(`the validation code ${entry.name} is not rendered in the page`);
  return text;
}

export const errorsGenerator: Generator = {
  script: 'docs:gen:errors',
  page: 'reference/errors.md',
  generate: generateErrorsPage,
};

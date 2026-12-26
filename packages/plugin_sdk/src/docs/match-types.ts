// The docs-match-types check (`npm run check:docs-match-types`).
//
// The SDK README and the walkthrough name CLI commands, CLI flags and host members. Each name must exist:
//   - `golpo-plugin <command>`: the command is one of COMMANDS, exported by src/cli.ts;
//   - `--flag`: on code that names golpo-plugin, the option string appears in the CLI source (src/cli.ts and the
//     command modules under src/commands/ and src/sign/, which the CLI dispatches to);
//   - `host.a.b` in a code span: the path resolves through the members of types/host.d.ts (the root members are
//     those of HostBase and of the interfaces the grants add; a member's type is followed when it names an interface).
// Only code spans and fenced code are read, so prose is never checked. A `host.` name that is a file name
// (`host.d.ts`, `host.test.ts`) is not a member and is skipped.
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import ts from 'typescript';
import { COMMANDS } from '../cli.js';

/** The host root: the interfaces whose members `host` has in API 1.0 (see the grants in types/host.d.ts). */
export const HOST_ROOT_INTERFACES = ['HostBase', 'HostWithFetch', 'HostWithSecureStorage', 'HostWithAccount'] as const;

const FILE_EXTENSIONS = new Set(['ts', 'js', 'mjs', 'cjs', 'json', 'md']);

/** A member table: member name to the name of the interface its type refers to (undefined when none). */
export type MemberTable = ReadonlyMap<string, string | undefined>;

export interface DocText {
  readonly label: string;
  readonly text: string;
}

/** What the docs may name: the commands, the flags and the host members that exist. */
export interface KnownNames {
  readonly commands: ReadonlySet<string>;
  readonly flags: ReadonlySet<string>;
  /** The members of `host` (the root table) and of each interface a member refers to. */
  readonly host: { readonly root: MemberTable; readonly interfaces: ReadonlyMap<string, MemberTable> };
}

/** The code text of each line: fenced lines whole, prose lines only inside code spans. */
export function codeOfLines(markdown: string): { readonly line: number; readonly code: string }[] {
  const out: { line: number; code: string }[] = [];
  let fence: string | undefined;
  markdown.split('\n').forEach((raw, index) => {
    const line = index + 1;
    const trimmed = raw.trim();
    if (fence !== undefined) {
      if (/^(`{3,}|~{3,})$/.test(trimmed) && trimmed.startsWith(fence[0] ?? '') && trimmed.length >= fence.length) fence = undefined;
      else out.push({ line, code: raw });
      return;
    }
    const opening = /^\s*(`{3,}|~{3,})/.exec(raw);
    if (opening !== null) {
      fence = opening[1];
      return;
    }
    for (const span of raw.matchAll(/`([^`]+)`/g)) out.push({ line, code: span[1] ?? '' });
  });
  return out;
}

/** The problems of the docs, one line each: `label:line: message`. Empty when every name exists. */
export function matchProblems(docs: readonly DocText[], known: KnownNames): string[] {
  const problems: string[] = [];
  for (const doc of docs) {
    for (const { line, code } of codeOfLines(doc.text)) {
      const where = `${doc.label}:${line}:`;
      for (const match of code.matchAll(/(?<![\w-])golpo-plugin\s+([a-z][a-z-]*)/g)) {
        const command = match[1] ?? '';
        if (!known.commands.has(command)) problems.push(`${where} golpo-plugin ${command} is not a command in src/cli.ts`);
      }
      // Flags are read only on code that names golpo-plugin: `npm run x -- --check` belongs to npm, not to the CLI.
      // The options of `npx` before the command (`npx --yes --package <sdk> golpo-plugin init`) are npx's own.
      if (code.includes('golpo-plugin')) {
        const own = code.replace(/(?<![\w-])npx\s.*?(?<![\w-])golpo-plugin(?![\w-])/g, 'golpo-plugin');
        for (const match of own.matchAll(/(?<![\w-])(--[a-z][a-z-]*[a-z])(?![\w-])/g)) {
          const flag = match[1] ?? '';
          if (!known.flags.has(flag)) problems.push(`${where} ${flag} is not an option in the CLI source`);
        }
      }
      for (const match of code.matchAll(/(?<![\w.])host((?:\.[A-Za-z_]\w*)+)/g)) {
        const segments = (match[1] ?? '').slice(1).split('.');
        if (FILE_EXTENSIONS.has(segments[segments.length - 1] ?? '')) continue;
        const problem = resolveHostPath(segments, known.host);
        if (problem !== undefined) problems.push(`${where} ${problem}`);
      }
    }
  }
  return problems;
}

/** Follows `segments` from the root table; the problem text when a segment is not a member. */
export function resolveHostPath(
  segments: readonly string[],
  host: { readonly root: MemberTable; readonly interfaces: ReadonlyMap<string, MemberTable> },
): string | undefined {
  let table: MemberTable = host.root;
  for (let i = 0; i < segments.length; i++) {
    const segment = segments[i] ?? '';
    const path = `host.${segments.slice(0, i + 1).join('.')}`;
    if (!table.has(segment)) return `${path} is not a member of host in types/host.d.ts`;
    if (i === segments.length - 1) return undefined;
    const typeName = table.get(segment);
    const next = typeName === undefined ? undefined : host.interfaces.get(typeName);
    if (next === undefined) return `${path} has no members in types/host.d.ts`;
    table = next;
  }
  return undefined;
}

/** Reads the member tables of host.d.ts with the TypeScript parser. */
export function hostMemberTables(hostTypes: string): { root: MemberTable; interfaces: ReadonlyMap<string, MemberTable> } {
  const file = ts.createSourceFile('host.d.ts', hostTypes, ts.ScriptTarget.ES2022, true);
  const declarations = new Map<string, ts.InterfaceDeclaration>();
  file.forEachChild((node) => {
    if (ts.isInterfaceDeclaration(node)) declarations.set(node.name.text, node);
  });
  const tables = new Map<string, MemberTable>();
  const tableOf = (name: string): MemberTable => {
    const known = tables.get(name);
    if (known !== undefined) return known;
    const declaration = declarations.get(name);
    if (declaration === undefined) throw new Error(`types/host.d.ts declares no interface ${name}`);
    const members = new Map<string, string | undefined>();
    for (const member of declaration.members) {
      if (!ts.isPropertySignature(member) && !ts.isMethodSignature(member)) continue;
      if (member.name === undefined || !ts.isIdentifier(member.name)) continue;
      const type = member.type !== undefined && ts.isTypeReferenceNode(member.type) && ts.isIdentifier(member.type.typeName) ? member.type.typeName.text : undefined;
      members.set(member.name.text, type);
    }
    tables.set(name, members);
    return members;
  };
  const root = new Map<string, string | undefined>();
  for (const name of HOST_ROOT_INTERFACES) for (const [member, type] of tableOf(name)) root.set(member, type);
  const interfaces = new Map<string, MemberTable>();
  for (const [name] of declarations) interfaces.set(name, tableOf(name));
  return { root, interfaces };
}

/** Every flag-like name the CLI source declares, from src/cli.ts and the command modules beside it. */
export function flagsInSource(sources: readonly string[]): Set<string> {
  const flags = new Set<string>();
  for (const source of sources) for (const match of source.matchAll(/(?<![\w-])(--[a-z][a-z-]*[a-z])(?![\w-])/g)) flags.add(match[1] ?? '');
  return flags;
}

/** Reads the names that exist from the package: src/cli.ts, src/commands, src/sign and types/host.d.ts. */
export function readKnownNames(packageRoot: string): KnownNames {
  const sourceFiles = [join(packageRoot, 'src', 'cli.ts')];
  for (const dir of ['commands', 'sign']) {
    const folder = join(packageRoot, 'src', dir);
    if (!existsSync(folder)) continue;
    for (const name of readdirSync(folder)) if (name.endsWith('.ts')) sourceFiles.push(join(folder, name));
  }
  const host = hostMemberTables(readFileSync(join(packageRoot, 'types', 'host.d.ts'), 'utf8'));
  return {
    commands: new Set<string>(COMMANDS),
    flags: flagsInSource(sourceFiles.map((file) => readFileSync(file, 'utf8'))),
    host,
  };
}

/** The docs the check reads: the SDK README and the walkthrough, both in the package root. */
export const CHECKED_DOCS = ['README.md', 'WALKTHROUGH.md'] as const;

export function readDocs(packageRoot: string): DocText[] {
  return CHECKED_DOCS.map((name) => ({ label: name, text: readFileSync(join(packageRoot, name), 'utf8') }));
}

export interface CheckOutput {
  out(text: string): void;
  err(text: string): void;
}

/** `npm run check:docs-match-types`: prints the problems and returns the exit code (0 pass, 1 fail). */
export function runCheckMatchTypesCli(packageRoot: string, io: CheckOutput = { out: (t) => process.stdout.write(t), err: (t) => process.stderr.write(t) }): number {
  const problems = matchProblems(readDocs(packageRoot), readKnownNames(packageRoot));
  if (problems.length > 0) {
    io.err(`docs do not match the types:\n${problems.map((p) => `  ${p}`).join('\n')}\n`);
    return 1;
  }
  io.out(`docs match the types: ${CHECKED_DOCS.join(', ')} name only commands, flags and host members that exist\n`);
  return 0;
}

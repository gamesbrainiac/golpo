// Compiles the samples against the SDK's shipped types, the way an author's project sees them.
//
// Every sample is a module of its own (`export {}` is added, so two samples may declare the same name), compiled
// strictly with only the ES2022 library (the sandbox has no DOM and no Node) and the SDK's `types/` through the
// `@golpoaudio/plugin-sdk` specifiers. The declaration the manifest makes (`GolpoHostGrants`) is a generated file from the
// sample's context; samples with the same context share one program, so the standard library is read once.
// Positions are mapped back to the sample's lines: the hidden preamble sits before the code and its lines count.
import { existsSync } from 'node:fs';
import { basename, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import ts from 'typescript';
import type { Sample, SampleContext } from './samples-extract.js';

const typesDir = fileURLToPath(new URL('../../types/', import.meta.url));

/** A compiler error placed in a sample: `index` is the 0-based code line, or -1 when it is in the preamble. */
export interface TypeProblem {
  readonly index: number;
  /** The line within the preamble, when `index` is -1. */
  readonly preambleLine?: number;
  readonly message: string;
}

/** The text of the project's grants declaration for a context (what `src/golpo-grants.d.ts` holds in a project). */
export function grantsDeclaration(context: SampleContext): string {
  const manifest = context.manifest;
  const permissions = manifest?.['permissions'] as { network?: unknown; secureStorage?: unknown } | undefined;
  const capabilities = Array.isArray(manifest?.['capabilities']) ? (manifest['capabilities'] as unknown[]) : context.capabilities;
  const network = manifest === undefined ? context.network.length > 0 : Array.isArray(permissions?.network) && permissions.network.length > 0;
  const secureStorage = manifest === undefined ? context.secureStorage : permissions?.secureStorage === true;
  const apiVersion = typeof manifest?.['apiVersion'] === 'string' ? manifest['apiVersion'] : context.apiVersion;
  const members = [`apiVersion: ${JSON.stringify(apiVersion).replace(/"/g, "'")};`];
  if (network) members.push('network: true;');
  if (secureStorage) members.push('secureStorage: true;');
  if (capabilities.includes('account')) members.push('account: true;');
  return `interface GolpoHostGrants {\n  ${members.join('\n  ')}\n}\n`;
}

const options: ts.CompilerOptions = {
  target: ts.ScriptTarget.ES2022,
  lib: ['lib.es2022.d.ts'],
  module: ts.ModuleKind.ESNext,
  moduleResolution: ts.ModuleResolutionKind.Bundler,
  types: [],
  strict: true,
  noEmit: true,
  skipLibCheck: true,
  allowJs: true,
  checkJs: true,
  forceConsistentCasingInFileNames: true,
  isolatedModules: true,
  verbatimModuleSyntax: true,
  paths: {
    '@golpoaudio/plugin-sdk': [join(typesDir, 'index.d.ts')],
    '@golpoaudio/plugin-sdk/host': [join(typesDir, 'host.d.ts')],
    '@golpoaudio/plugin-sdk/contracts': [join(typesDir, 'contracts.d.ts')],
    '@golpoaudio/plugin-sdk/entry-points': [join(typesDir, 'entry-points.d.ts')],
    '@golpoaudio/plugin-sdk/plugin': [join(typesDir, 'index.d.ts')],
  },
};

/** Source files read from disk are kept between programs (and between calls): the libraries do not change. */
const diskFiles = new Map<string, ts.SourceFile>();

/** The text of a sample as compiled, and how many lines come before its first code line. */
export function sampleText(sample: Sample): { text: string; offset: number } {
  const pre = sample.preamble?.text;
  if (pre === undefined || pre === '') return { text: sample.code, offset: 0 };
  return { text: `${pre}\n${sample.code}`, offset: pre.split('\n').length };
}

const virtualName = (sample: Sample, n: number): string => join(sample.moduleDir, `.golpo-sample-${n}.${sample.lang}`);

/**
 * Compiles `samples` (each in its own file) and returns the compiler errors of each sample, in line order.
 * Samples with the same grants declaration are compiled in one program.
 */
export function typecheckSamples(samples: readonly Sample[]): Map<Sample, TypeProblem[]> {
  const result = new Map<Sample, TypeProblem[]>();
  const groups = new Map<string, Sample[]>();
  for (const sample of samples) {
    result.set(sample, []);
    const key = grantsDeclaration(sample.context);
    groups.set(key, [...(groups.get(key) ?? []), sample]);
  }
  let previous: ts.Program | undefined;
  let counter = 0;
  for (const [declaration, group] of groups) {
    const virtual = new Map<string, string>();
    const owners = new Map<string, { sample: Sample; offset: number }>();
    const grantsFile = join(typesDir, '..', `.golpo-grants-${counter}.d.ts`);
    virtual.set(grantsFile, declaration);
    for (const sample of group) {
      const file = virtualName(sample, counter++);
      const { text, offset } = sampleText(sample);
      virtual.set(file, `${text}\nexport {};\n`);
      owners.set(file, { sample, offset });
    }
    const host = ts.createCompilerHost(options);
    const { getSourceFile, fileExists, readFile } = host;
    host.fileExists = (name) => virtual.has(name) || fileExists.call(host, name);
    host.readFile = (name) => virtual.get(name) ?? readFile.call(host, name);
    host.getSourceFile = (name, languageVersion, onError, shouldCreate) => {
      const text = virtual.get(name);
      if (text !== undefined) return ts.createSourceFile(name, text, languageVersion, true, basename(name).endsWith('.js') ? ts.ScriptKind.JS : ts.ScriptKind.TS);
      const cached = diskFiles.get(name);
      if (cached !== undefined) return cached;
      const loaded = getSourceFile.call(host, name, languageVersion, onError, shouldCreate);
      if (loaded !== undefined && existsSync(name)) diskFiles.set(name, loaded);
      return loaded;
    };
    const program = ts.createProgram({
      rootNames: [join(typesDir, 'index.d.ts'), grantsFile, ...owners.keys()],
      options,
      host,
      ...(previous === undefined ? {} : { oldProgram: previous }),
    });
    previous = program;
    for (const [file, { sample, offset }] of owners) {
      const source = program.getSourceFile(file);
      if (source === undefined) continue;
      const found = [...program.getSyntacticDiagnostics(source), ...program.getSemanticDiagnostics(source)];
      const problems = result.get(sample) ?? [];
      for (const d of found) {
        const message = `TS${d.code}: ${ts.flattenDiagnosticMessageText(d.messageText, '\n').split('\n')[0] ?? ''}`;
        const at = d.start === undefined ? 0 : source.getLineAndCharacterOfPosition(d.start).line;
        if (at < offset) problems.push({ index: -1, preambleLine: at + 1, message });
        else problems.push({ index: Math.min(at - offset, Math.max(0, sample.lines.length - 1)), message });
      }
      problems.sort((a, b) => a.index - b.index || a.message.localeCompare(b.message));
    }
  }
  return result;
}

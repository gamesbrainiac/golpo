// Finds the code samples of one page: the fenced blocks of the page after its includes are expanded, with the
// mark and attributes of each, and where every line came from (the page, an included file, an included fragment).
import { existsSync, readFileSync, statSync } from 'node:fs';
import { dirname, isAbsolute, resolve } from 'node:path';
import MarkdownIt from 'markdown-it';
import type { SourceLine } from './includes.js';
import { type Layout, isInside, labelOf } from './paths.js';
import { parseInfo } from './samples-info.js';

/** One problem: where it is as `<label>:<line>` and what is wrong. */
export interface Problem {
  readonly label: string;
  readonly line: number;
  readonly message: string;
}

/** What the docs say a `run` sample does and returns. */
export interface Expectation {
  /** The arguments of the call (a JSON array; none when the block is absent). */
  readonly args: readonly unknown[];
  /** The result the call must return, or the error it must fail with. */
  readonly outcome: { readonly kind: 'output'; readonly value: unknown } | { readonly kind: 'error'; readonly code: string; readonly reason: string | undefined };
  /** Where the expectation is stated (its fence), for mismatch messages. */
  readonly line: SourceLine;
}

/** The facts a sample's declarations and `host` depend on. */
export interface SampleContext {
  readonly apiVersion: string;
  readonly capabilities: readonly string[];
  readonly network: readonly string[];
  readonly secureStorage: boolean;
  /** The manifest file the context was read from, when `manifest=` names one. */
  readonly manifest: Readonly<Record<string, unknown>> | undefined;
}

export interface Sample {
  readonly page: string;
  readonly mark: 'run' | 'typecheck';
  readonly lang: 'ts' | 'js';
  /** The fence line: where the block starts in the page (or in the file the page includes it from). */
  readonly fence: SourceLine;
  /** The lines of the code, each with the file and line it came from. */
  readonly lines: readonly SourceLine[];
  readonly code: string;
  /** Hidden code put before the sample: text and its label for messages. */
  readonly preamble: { readonly text: string; readonly label: string } | undefined;
  readonly context: SampleContext;
  /** `run` only. */
  readonly entry: string | undefined;
  readonly fixtures: string | undefined;
  readonly expectation: Expectation | undefined;
  /** Where the sample lies: the directory its relative paths are read from. */
  readonly dir: string;
  /** The folder the sample's module sits in for the compiler: the folder of an included code file, so its relative imports resolve, else `dir`. */
  readonly moduleDir: string;
}

export interface PageSamples {
  readonly samples: readonly Sample[];
  readonly illustrative: number;
  /** Fenced blocks of other languages, left alone. */
  readonly other: number;
  readonly problems: readonly Problem[];
}

const CAPABILITIES = ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'];
const HOST_PATTERN = /^(\*\.)?[a-z0-9]([a-z0-9.-]*[a-z0-9])?$/;
const EXPECTATION_WORDS = ['input', 'output', 'error'];

/**
 * Plugin code is not allowed in an illustrative sample (it would never be compiled). These are the signs of it:
 * the SDK, a `definePlugin` call, the `host` object and exports.
 */
const PLUGIN_CODE: readonly { readonly pattern: RegExp; readonly what: string }[] = [
  { pattern: /@golpoaudio\/plugin-sdk/, what: 'an import of the SDK' },
  { pattern: /\bdefinePlugin\b/, what: 'definePlugin' },
  { pattern: /\bhost\s*\.\s*[A-Za-z]/, what: 'the host object' },
  { pattern: /^\s*export\s/m, what: 'an export' },
];

function stripComments(code: string): string {
  return code.replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' ')).replace(/\/\/[^\n]*/g, '');
}

/** Resolves a path attribute against the directory the sample lies in; it must stay inside the repository. */
function resolveAttr(layout: Layout, dir: string, value: string): string | string[] {
  if (isAbsolute(value)) return ['must be a relative path'];
  const target = resolve(dir, value);
  if (!isInside(layout.repoRoot, target)) return ['escapes the repository root'];
  if (!existsSync(target)) return [`not found: no file ${labelOf(layout, target)}`];
  return target;
}

/** Reads the sample blocks of one page. `lines` is the page after include expansion (see includes.ts). */
export function extractPage(page: string, lines: readonly SourceLine[], layout: Layout): PageSamples {
  const problems: Problem[] = [];
  const samples: Sample[] = [];
  let illustrative = 0;
  let other = 0;
  const tokens = new MarkdownIt({ html: false, linkify: false, typographer: false }).parse(lines.map((l) => l.text).join('\n'), {});
  const consumed = new Set<number>();

  const fail = (at: SourceLine, message: string): void => {
    problems.push({ label: at.label, line: at.line, message });
  };
  const failBlock = (at: SourceLine, message: string): void => {
    const where = at.label === page ? '' : ` (page ${page})`;
    fail(at, `${message}${where}`);
  };

  tokens.forEach((token, index) => {
    if (token.type !== 'fence' || token.map === null) return;
    const start = token.map[0];
    const fence = lines[start];
    if (fence === undefined) return;
    const info = parseInfo(token.info);
    if (info.checked === undefined) {
      other += 1;
      return;
    }
    for (const error of info.errors) failBlock(fence, error);
    if (info.mark === undefined || info.errors.length > 0) return;
    // The body: the lines between the fence lines. A fence the page closes itself has its closing fence last.
    const end = token.map[1];
    const closed = /^\s*(`{3,}|~{3,})\s*$/.test(lines[end - 1]?.text ?? '') && end - 1 > start;
    const body = lines.slice(start + 1, closed ? end - 1 : end);
    const code = token.content.replace(/\n$/, '');
    if (info.mark === 'illustrative') {
      illustrative += 1;
      const plain = stripComments(code);
      const found = PLUGIN_CODE.find((p) => p.pattern.test(plain));
      if (found !== undefined) {
        failBlock(fence, `an illustrative sample must not contain plugin code (found ${found.what}): mark it ${info.lang} typecheck or ${info.lang} run`);
      }
      return;
    }
    const dir = dirname(fence.abs);
    const before = problems.length;
    const attrs = info.attrs;

    const pathAttr = (key: string): string | undefined => {
      const value = attrs.get(key);
      if (value === undefined) return undefined;
      const result = resolveAttr(layout, dir, value);
      if (typeof result === 'string') return result;
      failBlock(fence, `${key} "${value}" ${result[0] ?? ''}`);
      return undefined;
    };

    let manifest: Record<string, unknown> | undefined;
    const manifestFile = pathAttr('manifest');
    if (manifestFile !== undefined) {
      try {
        const parsed: unknown = JSON.parse(readFileSync(manifestFile, 'utf8'));
        if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) throw new Error('not a JSON object');
        manifest = parsed as Record<string, unknown>;
      } catch (e) {
        failBlock(fence, `manifest "${attrs.get('manifest') ?? ''}" cannot be read: ${(e as Error).message}`);
      }
      for (const other of ['capabilities', 'network', 'secureStorage']) {
        if (attrs.has(other)) failBlock(fence, `${other} cannot be combined with manifest (the manifest states it)`);
      }
    }
    const list = (key: string, valid: (item: string) => boolean, what: string): string[] => {
      const value = attrs.get(key);
      if (value === undefined) return [];
      const items = value.split(',');
      for (const item of items) if (!valid(item)) failBlock(fence, `${key} "${item}" is not ${what}`);
      return items;
    };
    let secureStorage = false;
    const flag = attrs.get('secureStorage');
    if (flag !== undefined) {
      if (flag === 'true' || flag === 'false') secureStorage = flag === 'true';
      else failBlock(fence, `secureStorage must be true or false, not "${flag}"`);
    }
    const capabilities = list('capabilities', (c) => CAPABILITIES.includes(c), `a capability (${CAPABILITIES.join(', ')})`);
    const network = list('network', (h) => HOST_PATTERN.test(h), 'a host name such as books.example.org or *.example.org');

    let preamble: Sample['preamble'];
    const preambleFile = pathAttr('preamble');
    if (preambleFile !== undefined) {
      if (!statSync(preambleFile).isFile()) failBlock(fence, `preamble "${attrs.get('preamble') ?? ''}" is not a file`);
      else preamble = { text: readFileSync(preambleFile, 'utf8').replace(/\n$/, ''), label: labelOf(layout, preambleFile) };
    }
    let fixtures: string | undefined;
    const fixturesDir = pathAttr('fixtures');
    if (fixturesDir !== undefined) {
      if (!statSync(fixturesDir).isDirectory()) failBlock(fence, `fixtures "${attrs.get('fixtures') ?? ''}" is not a directory`);
      else fixtures = fixturesDir;
    }

    const expectationAfter = (from: number): Expectation | undefined => {
      let args: unknown[] | undefined;
      let outcome: Expectation['outcome'] | undefined;
      let at: SourceLine | undefined;
      for (let next = from + 1; next < tokens.length; next++) {
        const t = tokens[next];
        if (t === undefined || t.type !== 'fence' || t.level !== token.level || t.map === null) break;
        const words = parseInfo(t.info);
        const kind = words.lang === 'json' ? words.words[0] : undefined;
        if (kind === undefined || !EXPECTATION_WORDS.includes(kind)) break;
        consumed.add(next);
        const here = lines[t.map[0]] ?? fence;
        for (const error of words.errors) failBlock(here, error);
        if (words.words.length > 1) failBlock(here, `unexpected "${words.words[1] ?? ''}" after json ${kind}`);
        let value: unknown;
        try {
          value = JSON.parse(t.content);
        } catch (e) {
          failBlock(here, `the json ${kind} block is not valid JSON: ${(e as Error).message}`);
          continue;
        }
        if (kind === 'input') {
          if (args !== undefined) failBlock(here, 'a run sample has one json input block');
          else if (!Array.isArray(value)) failBlock(here, 'the json input block must be a JSON array of the call arguments');
          else args = value;
        } else if (outcome !== undefined) {
          failBlock(here, 'a run sample has one json output or json error block, not two');
        } else if (kind === 'output') {
          outcome = { kind: 'output', value };
          at = here;
        } else {
          const record = value as Record<string, unknown> | null;
          const keys = typeof record === 'object' && record !== null && !Array.isArray(record) ? Object.keys(record) : [];
          const code = record?.['code'];
          const reason = record?.['reason'];
          if (typeof code !== 'string' || keys.some((k) => k !== 'code' && k !== 'reason') || (reason !== undefined && typeof reason !== 'string')) {
            failBlock(here, 'the json error block must be an object with a string "code" and optionally a string "reason"');
          } else {
            outcome = { kind: 'error', code, reason };
            at = here;
          }
        }
      }
      if (outcome === undefined) {
        if (!problems.slice(before).some((p) => p.label === fence.label && p.message.includes('json'))) {
          failBlock(fence, 'a run sample must state its result: follow it with a json output block (or a json error block)');
        }
        return undefined;
      }
      return { args: args ?? [], outcome, line: at ?? fence };
    };

    let entry: string | undefined;
    let expectation: Expectation | undefined;
    if (info.mark === 'run') {
      entry = attrs.get('entry');
      if (entry === undefined) failBlock(fence, 'a run sample needs entry=<entry point> (the function the docs call)');
      else if (!/^[A-Za-z_$][\w$]*$/.test(entry)) failBlock(fence, `entry "${entry}" is not a function name`);
      expectation = expectationAfter(index);
    }

    if (problems.length > before) return;
    samples.push({
      page,
      mark: info.mark,
      lang: info.checked,
      fence,
      lines: body,
      code,
      preamble,
      context: { apiVersion: '1.0', capabilities, network, secureStorage, manifest },
      entry,
      fixtures,
      expectation,
      dir,
      moduleDir: fence.codeDir ?? dir,
    });
  });

  tokens.forEach((token, index) => {
    if (token.type !== 'fence' || token.map === null || consumed.has(index)) return;
    const info = parseInfo(token.info);
    const kind = info.lang === 'json' ? info.words[0] : undefined;
    if (kind !== undefined && EXPECTATION_WORDS.includes(kind)) {
      const at = lines[token.map[0]];
      if (at !== undefined) failBlock(at, `a json ${kind} block belongs right after a ts run sample, and this one does not follow one`);
    }
  });

  return { samples, illustrative, other, problems };
}

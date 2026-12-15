import { resolve } from 'node:path';
import { checkGuideStructure, structureSummary } from './check-guide-structure.js';
import { layoutFor } from './paths.js';
import { examplesUsedBy, runExampleTests } from './run-example-tests.js';
import { checkSamples, matches } from './samples-check.js';
import { listPages } from './site.js';

export interface SamplesCliDefaults {
  /** The docs source folder used when `--docs` is not given. */
  readonly docs: string;
}

const USAGE = `usage: npm run test:docs -- [--docs <docs/plugins folder>] [--verbose] [--only structure] [page ...]

Checks every code sample of the plugin author docs. Each fenced ts/js block needs a mark after the language:
  ts run           compiled against the SDK types and run on the harness; the page states the call and the result
  ts typecheck     compiled against the SDK types
  ts illustrative  not checked (an excerpt for explanation; it may not contain plugin code)
Other languages (json, sh, text) are not checked here. A page is named like guides/search (or guides/search.md);
a folder name selects its pages; with no page every page is checked.
The same run checks the structure of the capability guides among those pages (the six sections of each) and runs the
tests of the worked examples the pages include from examples/. With --only structure it does only the structure check.

Exit codes: 0 all samples pass, 1 a sample or page has problems (printed as <page>:<line>: <message>), 2 bad arguments.`;

type Write = (text: string) => void;

/** Runs the sample check from command-line arguments. Returns the process exit code. */
export async function runDocsTestCli(
  argv: readonly string[],
  defaults: SamplesCliDefaults,
  stdout: Write = (text) => process.stdout.write(text),
  stderr: Write = (text) => process.stderr.write(text),
): Promise<number> {
  let docs = defaults.docs;
  let verbose = false;
  let onlyStructure = false;
  const pages: string[] = [];
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i] ?? '';
    if (arg === '--help' || arg === '-h') {
      stdout(`${USAGE}\n`);
      return 0;
    }
    if (arg === '--verbose') {
      verbose = true;
    } else if (arg === '--only' || arg.startsWith('--only=')) {
      const value = arg.startsWith('--only=') ? arg.slice(7) : argv[++i];
      if (value !== 'structure') {
        stderr(`--only ${value ?? ''} is not available: the only check to name is structure\n`);
        return 2;
      }
      onlyStructure = true;
    } else if (/^--docs(=|$)/.test(arg)) {
      const value = arg.includes('=') ? arg.slice(arg.indexOf('=') + 1) : argv[++i];
      if (value === undefined || value === '') {
        stderr('--docs needs a folder\n');
        return 2;
      }
      docs = resolve(value);
    } else if (arg.startsWith('-')) {
      stderr(`unknown argument: ${arg}\n${USAGE}\n`);
      return 2;
    } else {
      pages.push(arg);
    }
  }

  const layout = layoutFor(docs);
  if (onlyStructure) {
    const structure = checkGuideStructure(layout, pages);
    if (structure.problems.length > 0) {
      stderr(`${structure.problems.join('\n')}\n`);
      return 1;
    }
    stdout(`${structureSummary(structure)}\n`);
    return 0;
  }

  const result = await checkSamples({ docsDir: docs, pages, verbose });
  if (result.unmatched.length > 0) {
    stderr(`no page matches: ${result.unmatched.join(', ')}\n`);
    return 2;
  }
  for (const line of result.passed) stdout(`${line}\n`);
  const { run, typecheck, illustrative, pages: count } = result.counts;
  const summary = `docs samples: ${run} run, ${typecheck} typecheck, ${illustrative} illustrative in ${count} page${count === 1 ? '' : 's'}`;
  const selected = pages.length === 0 ? listPages(layout.docsDir) : listPages(layout.docsDir).filter((page) => pages.some((filter) => matches(page, filter)));
  const structure = checkGuideStructure(layout, pages);
  const examples = result.ok ? runExampleTests(layout, examplesUsedBy(layout, selected), verbose) : { ok: true, output: '' };
  if (!result.ok || structure.problems.length > 0 || !examples.ok) {
    for (const message of result.problems) stderr(`${message}\n`);
    for (const message of structure.problems) stderr(`${message}\n`);
    if (!examples.ok) stderr(examples.output);
    const total = result.problems.length + structure.problems.length + (examples.ok ? 0 : 1);
    stderr(`${summary}: ${total} problem(s)\n`);
    return 1;
  }
  stdout(examples.output);
  stdout(`${summary}: all good\n`);
  return 0;
}

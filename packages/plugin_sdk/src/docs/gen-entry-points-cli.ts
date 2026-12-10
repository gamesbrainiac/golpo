import { entryPointsGenerator } from './gen-entry-points.js';
import { type GenCliDefaults, runGenCli } from './gen-core.js';

/** Entry of `npm run docs:gen:entry-points`. Returns the process exit code. */
export function runDocsGenEntryPointsCli(
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout?: (text: string) => void,
  stderr?: (text: string) => void,
): number {
  return runGenCli(entryPointsGenerator, argv, defaults, stdout, stderr);
}

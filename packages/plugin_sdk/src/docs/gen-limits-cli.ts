import { limitsGenerator } from './gen-limits-page.js';
import { type GenCliDefaults, runGenCli } from './gen-core.js';

/** Entry of `npm run docs:gen:limits`. Returns the process exit code. */
export function runDocsGenLimitsCli(
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout?: (text: string) => void,
  stderr?: (text: string) => void,
): number {
  return runGenCli(limitsGenerator, argv, defaults, stdout, stderr);
}

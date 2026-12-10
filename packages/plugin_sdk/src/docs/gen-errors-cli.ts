import { type GenCliDefaults, runGenCli } from './gen-core.js';
import { errorsGenerator } from './gen-errors.js';

/** Entry of `npm run docs:gen:errors`. Returns the process exit code. */
export function runDocsGenErrorsCli(
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout?: (text: string) => void,
  stderr?: (text: string) => void,
): number {
  return runGenCli(errorsGenerator, argv, defaults, stdout, stderr);
}

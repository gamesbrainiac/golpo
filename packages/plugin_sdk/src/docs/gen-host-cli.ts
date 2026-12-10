import { type GenCliDefaults, runGenCli } from './gen-core.js';
import { hostGenerator } from './gen-host.js';

/** Entry of `npm run docs:gen:host`. Returns the process exit code. */
export function runDocsGenHostCli(
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout?: (text: string) => void,
  stderr?: (text: string) => void,
): number {
  return runGenCli(hostGenerator, argv, defaults, stdout, stderr);
}

import { type GenCliDefaults, runGenCli } from './gen-core.js';
import { manifestGenerator } from './gen-manifest.js';

/** Entry of `npm run docs:gen:manifest`. Returns the process exit code. */
export function runDocsGenManifestCli(
  argv: readonly string[],
  defaults: GenCliDefaults,
  stdout?: (text: string) => void,
  stderr?: (text: string) => void,
): number {
  return runGenCli(manifestGenerator, argv, defaults, stdout, stderr);
}

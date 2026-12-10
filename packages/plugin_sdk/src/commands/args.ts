// Argument parsing shared by `pack` and `verify`: positionals, value options and flags.

export interface ParsedArgs {
  readonly positionals: string[];
  readonly values: Map<string, string>;
  readonly flags: Set<string>;
  readonly help: boolean;
}

export interface ArgSpec {
  /** Options that take a value (`--out <file>` or `--out=<file>`). */
  readonly values: readonly string[];
  /** Options without a value. */
  readonly flags: readonly string[];
}

/** Parses `args`; returns an error message for an unknown option, a missing value or a repeated option. */
export function parseArgs(args: readonly string[], spec: ArgSpec): ParsedArgs | string {
  const positionals: string[] = [];
  const values = new Map<string, string>();
  const flags = new Set<string>();
  let help = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i] as string;
    if (arg === '-h' || arg === '--help') {
      help = true;
      continue;
    }
    if (arg.startsWith('-') && arg !== '-') {
      const eq = arg.indexOf('=');
      const name = eq < 0 ? arg : arg.slice(0, eq);
      if (spec.flags.includes(name)) {
        if (eq >= 0) return `${name} takes no value`;
        flags.add(name);
        continue;
      }
      if (!spec.values.includes(name)) return `unknown option ${name}`;
      if (values.has(name)) return `${name} given more than once`;
      const value = eq < 0 ? args[++i] : arg.slice(eq + 1);
      if (value === undefined || value === '') return `${name} needs a value`;
      values.set(name, value);
      continue;
    }
    positionals.push(arg);
  }
  return { positionals, values, flags, help };
}

// `npm run sync:skill` / `npm run check:skill`: the one source of the golpo-plugin skill is
// skills/golpo-plugin/ in this package. The package ships it, `golpo-plugin init` copies it into a new project
// (.claude/skills/golpo-plugin/ and .agents/skills/golpo-plugin/), and this script mirrors it into the Golpo
// repository's own `.claude/skills/golpo-plugin/` and `.agents/skills/golpo-plugin/` (one copy for each agent tool).
//
//   node scripts/sync-skill.mjs            write the mirrors (removes files of a mirror that the source no longer has)
//   node scripts/sync-skill.mjs --check    write nothing; exit 1 naming each mirror file that is missing, differs or is extra
//   --repo <dir>                           the repository root to mirror into (default: two levels above this package)
//
// Plain Node, no network, no dependency.
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export const SKILL = 'golpo-plugin';
export const MIRRORS = ['.claude/skills', '.agents/skills'];

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');

/** Every file below `dir` as a sorted, `/`-separated relative path. */
export function listFiles(dir, prefix = '') {
  if (!existsSync(dir)) return [];
  return readdirSync(join(dir, prefix), { withFileTypes: true })
    .flatMap((e) => {
      const rel = prefix === '' ? e.name : `${prefix}/${e.name}`;
      return e.isDirectory() ? listFiles(dir, rel) : [rel];
    })
    .sort();
}

/** The problems of one mirror: a file that is missing, differs, or is not in the source. */
export function compare(source, mirror) {
  const problems = [];
  const have = new Set(listFiles(mirror));
  for (const rel of listFiles(source)) {
    if (!have.has(rel)) problems.push(`${join(mirror, rel)} is missing`);
    else if (!readFileSync(join(source, rel)).equals(readFileSync(join(mirror, rel)))) problems.push(`${join(mirror, rel)} differs from the source`);
    have.delete(rel);
  }
  for (const rel of have) problems.push(`${join(mirror, rel)} is not in the source`);
  return problems;
}

function write(source, mirror) {
  rmSync(mirror, { recursive: true, force: true });
  for (const rel of listFiles(source)) {
    const target = join(mirror, rel);
    mkdirSync(dirname(target), { recursive: true });
    writeFileSync(target, readFileSync(join(source, rel)));
  }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const argv = process.argv.slice(2);
  const at = argv.indexOf('--repo');
  const repo = resolve(at >= 0 ? (argv[at + 1] ?? '') : join(packageRoot, '..', '..'));
  const source = join(packageRoot, 'skills', SKILL);
  if (listFiles(source).length === 0 || !existsSync(join(source, 'SKILL.md'))) {
    console.error(`sync:skill: the source ${source}/SKILL.md does not exist`);
    process.exit(1);
  }
  const mirrors = MIRRORS.map((m) => join(repo, m, SKILL));
  if (argv.includes('--check')) {
    const problems = mirrors.flatMap((m) => compare(source, m));
    if (problems.length > 0) {
      console.error(`check:skill: the mirrors of packages/plugin_sdk/skills/${SKILL}/ are out of date:`);
      for (const p of problems) console.error(`  ${p}`);
      console.error('run: npm --prefix packages/plugin_sdk run sync:skill   (edit the source, never a mirror)');
      process.exit(1);
    }
    console.log(`check:skill: ${mirrors.length} mirrors equal the source`);
  } else {
    for (const m of mirrors) write(source, m);
    console.log(`sync:skill: wrote ${mirrors.length} mirrors of the skill`);
  }
}

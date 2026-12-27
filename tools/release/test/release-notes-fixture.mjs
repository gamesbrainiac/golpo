// A throwaway git repository with chosen commit messages, for the release-notes tests and steps (task 4.3).
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const GIT = ['-c', 'user.name=Test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', '-c', 'tag.gpgsign=false'];

export function createNotesRepo({ pubspec = '0.3.0+1' } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'golpo-notes-'));
  const run = (...args) => {
    const r = spawnSync('git', ['-C', root, ...GIT, ...args], { encoding: 'utf8' });
    if (r.status !== 0) throw new Error(`git ${args.join(' ')}: ${r.stderr}`);
    return r.stdout.trim();
  };
  run('init', '-q', '-b', 'main');
  mkdirSync(join(root, 'app'));
  writeFileSync(join(root, 'app', 'pubspec.yaml'), `name: golpo\nversion: ${pubspec}\n`);
  let n = 0;
  const repo = {
    root,
    git: run,
    /** A commit with exactly this message (given through a file, so any text is possible). */
    commit(message) {
      n += 1;
      writeFileSync(join(root, 'f.txt'), `${n}\n`);
      writeFileSync(join(root, '.msg'), message);
      run('add', 'f.txt');
      run('commit', '-q', '-F', '.msg');
    },
    tag(name) { run('tag', name); },
    merge(branchMessage) {
      const name = `side${n}`;
      run('checkout', '-q', '-b', name);
      repo.commit(branchMessage);
      run('checkout', '-q', 'main');
      run('merge', '--no-ff', '-q', '-m', `Merge branch ${name}`, name);
    },
    cleanup() { rmSync(root, { recursive: true, force: true }); },
  };
  repo.commit('chore: start');
  return repo;
}

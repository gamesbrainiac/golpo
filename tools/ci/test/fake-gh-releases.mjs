#!/usr/bin/env node
// A fake `gh` for tools/ci/test/prerelease-job.test.mjs. The "repository" is the JSON file $FAKE_STATE: { releases, refs, artifact,
// calls, fault }. It knows only the calls that the job `prerelease` may make; any other one is logged and fails.
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';

const file = process.env.FAKE_STATE;
const state = JSON.parse(readFileSync(file, 'utf8'));
const args = process.argv.slice(2);
const save = () => writeFileSync(file, JSON.stringify(state));
const stop = (text, code = 1) => {
  save();
  process.stderr.write(`gh: ${text}\n`);
  process.exit(code);
};
state.calls.push(args);
if (process.env.GH_TOKEN !== 'the-run') stop('no login');
if (state.fault === 'offline') stop('error connecting to api.github.com');

if (args[0] === 'api') {
  const rest = args.slice(1).filter((a) => a !== '--paginate');
  const [path] = rest;
  const jq = rest[1] === '--jq' ? rest[2] : null;
  if (rest.length !== (jq === null ? 1 : 3)) stop(`unexpected call: ${args.join(' ')}`, 64);
  const base = 'repos/gamesbrainiac/golpo/';
  const { artifact } = state;
  let answer;
  if (path === `${base}releases?per_page=100`) answer = state.releases;
  else if (path.startsWith(`${base}git/matching-refs/tags/`)) answer = state.refs.filter((r) => r.ref.startsWith(`refs/tags/${path.split('/tags/')[1]}`));
  else if (path === `${base}actions/artifacts/${artifact.id}`) answer = { id: artifact.id, name: artifact.name, workflow_run: { id: artifact.run } };
  else if (path === `${base}actions/artifacts/${artifact.id}/zip`) {
    save();
    process.stdout.write(readFileSync(artifact.zip));
    process.exit(0);
  } else stop('Not Found (HTTP 404)');
  const r = spawnSync('jq', ['-r', jq], { input: JSON.stringify(answer), encoding: 'utf8' });
  if (r.status !== 0) stop(r.stderr);
  save();
  process.stdout.write(r.stdout);
} else if (args[0] === 'release' && args[1] === 'create') {
  // what gh 2.x does with a file: draft, upload, publish; it removes its own draft when a step fails
  const [tag, asset] = args.slice(2);
  const value = (flag) => args[args.indexOf(flag) + 1];
  if (state.releases.some((r) => r.tag_name === tag && !r.draft)) stop('a release with the same tag name already exists');
  const release = { tag_name: tag, draft: true, prerelease: args.includes('--prerelease'), latest: !args.includes('--latest=false'), name: value('--title'), target: value('--target'), body: readFileSync(value('--notes-file'), 'utf8'), assets: [] };
  state.releases.unshift(release);
  if (state.fault === 'killed') stop('killed', 137); // the runner went away: the draft stays
  if (state.fault === 'upload') {
    state.releases.shift();
    stop('the upload failed');
  }
  const digest = createHash('sha256').update(readFileSync(asset)).digest('hex');
  release.assets.push({ name: asset, digest: `sha256:${state.fault === 'damaged' ? '0'.repeat(64) : digest}` });
  release.draft = false;
  if (!state.refs.some((r) => r.ref === `refs/tags/${tag}`)) state.refs.push({ ref: `refs/tags/${tag}`, object: { sha: release.target } });
  save();
} else stop(`unexpected call: ${args.join(' ')}`, 64);

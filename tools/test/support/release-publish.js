// Fixtures of the publish and withdraw scenarios of @release-pipeline (task OPN-414): the real `make release-publish` and
// `make release-withdraw` code (tools/release/release-publish.mjs, release-withdraw.mjs) in a throwaway repository against the
// FAKE GitHub on 127.0.0.1 of tools/release/test/publish-fixture.mjs. The keys are THROWAWAY keys made at run time in a
// temporary folder and deleted with it, the token is made up anew in every run, `gh` is a script that prints a name. Nothing
// here reaches GitHub, reads a real key or releases anything.
import assert from 'node:assert/strict';
import { addVersion } from '../../release/altstore.mjs';
import { addresses } from '../../release/releases-api.mjs';
import { runWithdraw } from '../../release/release-withdraw.mjs';
import { OWNER, createPublishFixture, makeToken, oldRelease, startFakeGitHub, withRelease } from '../../release/test/publish-fixture.mjs';

export const R = '/repos/gamesbrainiac/golpo-releases';
export const SOURCE = 'altstore/source.json';
/** A request of the fake as it is logged: `METHOD path`. */
export const at = (method, path) => new RegExp(`^${method} (?:/uploads)?${R}${path}$`);

/** Makes the fixture and a fake GitHub holding `state` (default: the releases repository after 1.3.2). Both are cleaned up by `world`. */
export async function publishSituation(world, { state = withRelease() } = {}) {
  const f = createPublishFixture();
  (world.rpCleanups ??= []).push(() => f.cleanup());
  const g = await startFakeGitHub({ token: f.token, ...state });
  world.rpCleanups.push(() => g.close());
  return { f, g };
}

/** What people see of the releases repository: published releases with their files, the files of the branch, the commits. */
export const view = (g) => ({
  releases: g.state.releases.filter((r) => !r.draft).map((r) => [r.tag_name, r.assets.map((a) => a.name).sort()]),
  files: { ...g.state.files },
  commits: g.state.commits.length,
});
export const names = (release) => release.assets.map((a) => a.name).sort();
export const listedVersions = (g) => {
  try {
    return JSON.parse(g.state.files[SOURCE]).apps.flatMap((a) => a.versions.map((v) => v.version));
  } catch {
    return [];
  }
};

// ----------------------------------------------------------------------------------------------- withdrawal

/** The releases repository after 1.3.2 and 1.4.0 (or only the versions named), each as release-publish leaves it. */
export function published(versions = ['1.3.2', '1.4.0']) {
  const state = withRelease(versions[0]);
  for (const [i, version] of versions.slice(1).entries()) {
    state.releases.push(oldRelease(version, { id: 14 + i, createdAt: `2026-12-${10 + i}T10:00:00Z` }));
    state.files[`checksums/${version}/SHA256SUMS`] = 'sums\n';
    if (!version.includes('-rc.')) state.files[SOURCE] = `${JSON.stringify(addVersion(JSON.parse(state.files[SOURCE]), { version, size: 3, date: '2026-12-10T10:00:00Z', notes: 'new' }), null, 2)}\n`;
  }
  return state;
}

/** One withdrawal by the owner at a (stand-in) terminal, against `g`. */
export async function withdraw(world, g, { token, tag = 'v1.4.0' }) {
  let out = '';
  const io = { isTerminal: true, write: (t) => (out += t), ask: async () => tag, askToken: async () => token };
  const error = await runWithdraw({ tag, io, account: async () => OWNER, at: addresses(g.url), wait: async () => {} }).then(() => null, (e) => e);
  assert.ok(!(out + (error?.message ?? '')).includes(token), 'the token is not shown');
  return { error, out };
}

/** A withdrawal situation: a fake GitHub with `versions` published, and the made-up token that it knows. */
export async function withdrawalSituation(world, versions) {
  const token = makeToken();
  const g = await startFakeGitHub({ token, ...published(versions) });
  (world.rpCleanups ??= []).push(() => g.close());
  const latest = async () => {
    const r = await fetch(`${g.url}${R}/releases/latest`, { headers: { authorization: `Bearer ${token}` } });
    return r.status === 200 ? (await r.json()).tag_name : r.status;
  };
  return { g, token, latest };
}

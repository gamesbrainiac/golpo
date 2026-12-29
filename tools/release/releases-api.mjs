// The client for GitHub's API that `make release-publish` (task 4.9) and `make release-withdraw` (task 4.11) use. It
// is given the releases token as a value; it reads no variable and no file to find one.
//
// THE TOKEN REACHES THE RELEASES REPOSITORY ONLY.
// - It is sent to two fixed hosts (api.github.com, uploads.github.com), over https with the certificate checked whatever the
//   environment says, and only for a path of the one releases repository. The one exception is `GET /user`: whose token is it.
//   Every other path is refused here before a connection is made.
// - A redirect is never followed with the token: the download of an asset ends on another host, which gets a plain request.
// - No text that this file throws or returns as a message holds the token: what GitHub answered is shortened, made plain and
//   searched for it first.
//
// WHAT A CALLER CAN RELY ON. A read is tried three times. A change is tried once, because a request without an answer may have
// been carried out, now OR LATER: such an ApiError has `unknown: true`, and that the change is not to be seen yet proves nothing.
// The one change that is sent again is the last step of commit(), which can only have one result however often it arrives.
//
// Node's own http and https are used and not fetch, whose client gives up when the answer to a long upload takes 5 minutes.
import { createHash } from 'node:crypto';
import { createReadStream } from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import { GITHUB_API, apiBase, plain } from './no-binaries.mjs';
import { REPO, downloadUrl } from './release-structure.mjs';

const REPO_PATH = `/repos/${REPO}`;
const IDLE_MS = 60_000;
const MAX_JSON = 32 * 1024 * 1024;
const READS = 3;
/** How often, and at most how long, an unanswered change is looked for. The waits grow, about 3 minutes together. */
export const LOOKS = 10;
export const lookPause = (n) => n * 3000;
const LOOK_MS = 6 * 60_000;
const SHA = /^[0-9a-f]{40}$/;
/** The hash that git gives a file: what GitHub's folder listings show, so that bytes can be compared without downloading them. */
export const gitBlobSha = (bytes) => createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex');
/** The hosts that GitHub sends a download to. */
const DOWNLOAD_HOST = /^[a-z0-9-]+\.githubusercontent\.com$/;

export class ApiError extends Error {
  /** `status`: GitHub's answer, or null without one. `unknown`: a change that may or may not have been made. */
  constructor(message, { status = null, unknown = false } = {}) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.unknown = unknown;
  }
}

/** The three addresses, or null when `option` is neither GitHub nor a fake API on this machine (for the tests). */
export function addresses(option) {
  const api = apiBase(option);
  if (api === null) return null;
  if (api === GITHUB_API) return { api, uploads: 'https://uploads.github.com', web: 'https://github.com' };
  return { api, uploads: `${api}/uploads`, web: `${api}/web` };
}

/** Refuses every path but those of the releases repository (and, for a read, `/user`). */
export function checkedPath(method, path) {
  const [name] = path.split('?');
  const ours = name === REPO_PATH || name.startsWith(`${REPO_PATH}/`);
  if (!(ours || (method === 'GET' && path === '/user')) || /[%\\#\s]|\/\/|(?:^|\/)\.\.?(?:\/|$)/.test(name)) {
    throw new ApiError(`refused: ${method} ${plain(name, 80)} is not a request to the releases repository, and the token is for nothing else`);
  }
  return path;
}

export function createReleasesApi({ token, at = addresses(), wait = (ms) => new Promise((r) => setTimeout(r, ms)) }) {
  const client = { signal: null };
  const secret = token ?? '';
  const safe = (text) => plain(secret ? String(text).replaceAll(secret, '[token]') : text, 200);
  const local = at.api !== GITHUB_API;

  /** One request, no redirect: { status, headers, body } (text), or { sha256, bytes } of the body with `hashOnly`. */
  function send(method, url, { headers = {}, body, file, hashOnly = false, withToken = true }) {
    const what = `${method} ${plain(url.pathname, 120)}`;
    return new Promise((resolve, reject) => {
      let settled = false;
      const fail = (why) => {
        if (settled) return;
        settled = true;
        request.destroy();
        source?.destroy();
        reject(new ApiError(`${what}: ${safe(why)}`, { unknown: method !== 'GET' && method !== 'HEAD' }));
      };
      const request = (url.protocol === 'https:' ? https : http).request(url, {
        method,
        ...(url.protocol === 'https:' ? { rejectUnauthorized: true } : {}),
        ...(client.signal ? { signal: client.signal } : {}),
        headers: {
          'User-Agent': 'golpo-release-tools',
          ...(withToken ? { Accept: 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28', Authorization: `Bearer ${secret}` } : {}),
          ...headers,
        },
      }, (response) => {
        const hash = createHash('sha256');
        const chunks = [];
        let bytes = 0;
        response.on('data', (chunk) => {
          bytes += chunk.length;
          if (hashOnly && response.statusCode === 200) hash.update(chunk);
          else if (bytes <= MAX_JSON) chunks.push(chunk);
          else fail('the answer is too long');
        });
        response.on('error', (e) => fail(e.code ?? e.name));
        response.on('aborted', () => fail('the connection was cut'));
        response.on('end', () => {
          if (settled) return;
          settled = true;
          source?.destroy();
          resolve({ status: response.statusCode, headers: response.headers, body: Buffer.concat(chunks).toString('utf8'), sha256: hash.digest('hex'), bytes });
        });
      });
      request.setTimeout(IDLE_MS, () => fail(`no answer for ${IDLE_MS / 1000} seconds`));
      request.on('error', (e) => fail(e.code ?? e.name));
      const source = file ? createReadStream(file.path) : null;
      if (source) {
        // what is sent is what was signed: the bytes are hashed on their way out
        const sent = createHash('sha256');
        source.on('data', (chunk) => sent.update(chunk));
        source.on('error', (e) => fail(e.code ?? e.name));
        source.on('end', () => (sent.digest('hex') === file.sha256 ? request.end() : fail('the file changed before it was uploaded')));
        source.pipe(request, { end: false });
      } else request.end(body);
    });
  }

  const answered = (method, path, r) => {
    let why = '';
    try {
      const { message, errors } = JSON.parse(r.body);
      why = [message, ...(Array.isArray(errors) ? errors.map((e) => e?.message ?? e?.code) : [])].filter((t) => typeof t === 'string').join('; ');
    } catch {
      // no JSON: the status says enough
    }
    // a 5xx may come from a gateway in front of a server that did carry the change out
    return new ApiError(`GitHub answered ${r.status} to ${method} ${plain(path.split('?')[0], 120)}${why ? `: ${safe(why)}` : ''}`, { status: r.status, unknown: method !== 'GET' && r.status >= 500 });
  };

  async function reading(attempt) {
    for (let n = 1; ; n++) {
      try {
        return await attempt();
      } catch (e) {
        if (!(e instanceof ApiError) || (e.status !== null && e.status < 500) || n === READS || client.signal?.aborted) throw e;
        await wait(n * 1000);
      }
    }
  }

  async function once(method, path, value) {
    const url = new URL(at.api + checkedPath(method, path));
    const body = value === undefined ? undefined : Buffer.from(JSON.stringify(value));
    const r = await send(method, url, { body, headers: body ? { 'Content-Type': 'application/json', 'Content-Length': body.length } : {} });
    if (r.status < 200 || r.status > 299) throw answered(method, path, r);
    if (r.status === 204) return null;
    try {
      return JSON.parse(r.body);
    } catch {
      throw new ApiError(`GitHub's answer to ${method} ${plain(path.split('?')[0], 120)} is not JSON`, { status: r.status, unknown: method !== 'GET' });
    }
  }
  const get = (path) => reading(() => once('GET', path));
  /** null for a 404 */
  const find = (path) => get(path).catch((e) => (e.status === 404 ? null : Promise.reject(e)));
  const change = (method, path, value) => once(method, `${REPO_PATH}${path}`, value);

  async function pages(path) {
    const all = [];
    for (let page = 1; page <= 50; page++) {
      const list = await get(`${REPO_PATH}${path}?per_page=100&page=${page}`);
      if (!Array.isArray(list)) throw new ApiError(`GitHub's answer for ${path} is not a list`);
      all.push(...list);
      if (list.length < 100) return all;
    }
    throw new ApiError(`the list ${path} has more than 5000 entries`);
  }

  return Object.assign(client, {
    /** Whose token it is. */
    user: () => get('/user'),
    repository: () => get(REPO_PATH),

    /** Every release, drafts included. */
    releases: () => pages('/releases'),
    /** What GitHub calls the latest release, or null. */
    latest: () => find(`${REPO_PATH}/releases/latest`),
    release: (id) => get(`${REPO_PATH}/releases/${Number(id)}`),
    createDraft: (fields) => change('POST', '/releases', { ...fields, draft: true }),
    updateRelease: (id, fields) => change('PATCH', `/releases/${Number(id)}`, fields),
    deleteRelease: (id) => change('DELETE', `/releases/${Number(id)}`),

    /** Uploads one file and returns the asset as GitHub has it. */
    async upload(id, { name, path, bytes, sha256 }) {
      const to = checkedPath('POST', `${REPO_PATH}/releases/${Number(id)}/assets?name=${encodeURIComponent(name)}`);
      const r = await send('POST', new URL(at.uploads + to), { file: { path, sha256 }, headers: { 'Content-Type': 'application/octet-stream', 'Content-Length': bytes } });
      if (r.status !== 201) throw answered('POST', to, r);
      const asset = JSON.parse(r.body);
      if (asset.name !== name || asset.size !== bytes || asset.state !== 'uploaded') throw new ApiError(`GitHub has ${plain(asset.name, 80)} with ${Number(asset.size)} bytes (${plain(asset.state, 20)}) after the upload of ${name} with ${bytes} bytes`);
      return asset;
    },

    /** Downloads an asset, also one of a draft, and returns { sha256, bytes }; the file is not kept. */
    downloadHash: (id) => reading(async () => {
      const path = checkedPath('GET', `${REPO_PATH}/releases/assets/${Number(id)}`);
      let r = await send('GET', new URL(at.api + path), { hashOnly: true, headers: { Accept: 'application/octet-stream' } });
      for (let hop = 0; hop < 3 && [301, 302, 303, 307, 308].includes(r.status); hop++) {
        let url;
        try {
          url = new URL(r.headers.location);
        } catch {
          throw new ApiError(`the download of asset ${Number(id)} was sent to no address`, { status: r.status });
        }
        if (!(local ? url.origin === at.api : url.protocol === 'https:' && DOWNLOAD_HOST.test(url.host))) throw new ApiError(`the download of asset ${Number(id)} was sent to ${plain(url.host, 60)}, which is not a host of GitHub's files`, { status: r.status });
        r = await send('GET', url, { hashOnly: true, withToken: false });
      }
      if (r.status !== 200) throw answered('GET', path, r);
      return { sha256: r.sha256, bytes: r.bytes };
    }),

    /** Can anybody, without signing in, download this asset of a published release? Only a 404 or 410 says no; an answer that says neither is an error. */
    isPublic: (tag, name) => reading(async () => {
      const url = new URL(downloadUrl(tag, name).replace('https://github.com', at.web));
      const r = await send('HEAD', url, { withToken: false });
      if ([200, 302].includes(r.status)) return true;
      if ([404, 410].includes(r.status)) return false;
      throw new ApiError(`GitHub answered ${r.status} for ${plain(name, 80)}, which does not say whether it can be downloaded`, { status: r.status });
    }),

    /** The commit a branch points at. */
    async head(branch) {
      const ref = await get(`${REPO_PATH}/git/ref/heads/${branch}`);
      if (!SHA.test(ref?.object?.sha ?? '')) throw new ApiError(`GitHub names no commit for the branch ${plain(branch, 40)}`);
      return ref.object.sha;
    },
    /** The names of the folders in `path` at a commit; none when there is no such folder. */
    async folders(path, commit) {
      const list = await find(`${REPO_PATH}/contents/${path}?ref=${commit}`);
      if (list === null) return [];
      if (!Array.isArray(list) || list.length >= 1000) throw new ApiError(`GitHub's answer for the folder ${path} is not a complete list`);
      return list.filter((e) => e.type === 'dir').map((e) => e.name);
    },
    /** The entries of the folder `path` at a commit as { name, type, sha }, `sha` being the git hash of a file; none when there is no such folder. */
    async files(path, commit) {
      const list = await find(`${REPO_PATH}/contents/${path}?ref=${commit}`);
      if (list === null) return [];
      if (!Array.isArray(list) || list.length >= 1000) throw new ApiError(`GitHub's answer for the folder ${path} is not a complete list`);
      return list.map((e) => ({ name: String(e.name), type: e.type, sha: SHA.test(e.sha ?? '') ? e.sha : null }));
    },
    /** The text of a file at a commit, or null when there is none. */
    async text(path, commit) {
      const file = await find(`${REPO_PATH}/contents/${path}?ref=${commit}`);
      if (file === null) return null;
      if (file.type !== 'file' || file.encoding !== 'base64') throw new ApiError(`GitHub does not give the content of ${path}`);
      return Buffer.from(file.content, 'base64').toString('utf8');
    },

    /**
     * ONE commit on `branch`: `change(head)` returns { path: text or Buffer } to write, made from the commit `head`. The branch is only
     * ever moved forward from that same commit, so a change that somebody else made meanwhile is never overwritten. Returns
     * the new commit. It throws when GitHub refused the change, or when the branch went another way so that the change cannot
     * happen any more. When neither is certain, the error has `unknown: true` and `commit`, which commitLanded() takes.
     */
    async commit({ branch, message, change: make, say = () => {} }) {
      const head = await client.head(branch);
      const files = await make(head);
      const { tree } = await get(`${REPO_PATH}/git/commits/${head}`);
      // a tree or a commit that no branch holds changes nothing, whether it was made or not
      const prepare = (path, value) => change('POST', path, value).catch((e) => Promise.reject(new ApiError(e.message, { status: e.status })));
      // a text is sent inside the tree; bytes (a picture) become a blob first, and the hash that GitHub names must be the one of these bytes
      const entries = [];
      for (const [path, content] of Object.entries(files)) {
        if (typeof content === 'string') {
          entries.push({ path, mode: '100644', type: 'blob', content });
          continue;
        }
        const wanted = gitBlobSha(content);
        const blob = await prepare('/git/blobs', { content: content.toString('base64'), encoding: 'base64' });
        if (blob?.sha !== wanted) throw new ApiError(`GitHub names another blob for ${plain(path, 80)} than the one of its bytes`);
        entries.push({ path, mode: '100644', type: 'blob', sha: wanted });
      }
      const next = await prepare('/git/trees', { base_tree: tree.sha, tree: entries });
      const made = await prepare('/git/commits', { message, tree: next.sha, parents: [head] });
      if (!SHA.test(made?.sha ?? '')) throw new ApiError('GitHub names no commit for the change');
      const commit = { branch, head, sha: made.sha };
      const until = Date.now() + LOOK_MS;
      let lost;
      for (let n = 1; n <= LOOKS && Date.now() < until; n++) {
        // sent again now and then: it moves the branch to this same commit or, when others went on from it, nowhere
        if ([1, 3, 6].includes(n)) {
          try {
            await change('PATCH', `/git/refs/heads/${branch}`, { sha: made.sha, force: false });
            return made.sha;
          } catch (e) {
            // a refusal is an answer to this request only, so it settles nothing when an earlier one is still open
            if (!e.unknown && !lost) throw e;
            lost ??= e;
          }
        }
        const landed = await client.commitLanded(commit).catch(() => null);
        if (landed === true) return made.sha;
        if (landed === false) throw new ApiError(`${lost.message}; the branch ${plain(branch, 40)} went another way meanwhile`, { status: lost.status });
        if (n === 1) say('GitHub did not answer whether the commit was made; looking for it, up to 6 minutes');
        await wait(lookPause(n));
      }
      throw Object.assign(new ApiError(lost.message, { status: lost.status, unknown: true }), { commit });
    },
    /** Is the commit in the branch? true; false when it cannot get there any more; null when it is not there yet. */
    async commitLanded({ branch, head, sha }) {
      const now = await client.head(branch);
      if (now === sha) return true;
      if (now === head) return null;
      const { status } = await get(`${REPO_PATH}/compare/${sha}...${now}`);
      if (status === 'ahead' || status === 'identical') return true; // somebody committed on top of it
      return status === 'diverged' ? false : null;
    },
  });
}

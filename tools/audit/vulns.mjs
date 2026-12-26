// Vulnerability audit (task FND-507). Needs the network, so it is its own step and it says so when it
// cannot run: a failed query is "NOT RUN", never "clean". Only package names and versions leave the machine:
//   npm   -> the npm registry bulk advisory endpoint, {name: [version]}
//   Pub and Maven (Gradle) -> api.osv.dev querybatch {package: {name, ecosystem}, version}, then GET /v1/vulns/<id>
// Nothing about the project, its owner, the repository or the machine is sent.
import { collectDependencies } from './licences.mjs';

export const DEFAULT_ENDPOINTS = {
  npm: 'https://registry.npmjs.org/-/npm/v1/security/advisories/bulk',
  osv: 'https://api.osv.dev',
};
const OSV_ECOSYSTEM = { dart: 'Pub', gradle: 'Maven' };
const FAILING = new Set(['high', 'critical']);

/** A query that did not complete; the audit then reports NOT RUN, not clean. */
export class AuditUnavailable extends Error {}

async function postJson(url, body, fetchImpl, timeoutMs) {
  let res;
  try {
    res = await fetchImpl(url, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'user-agent': 'golpo-audit' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(timeoutMs),
    });
  } catch (e) {
    throw new AuditUnavailable(`${new URL(url).host} unreachable (${e.cause?.code ?? e.message})`);
  }
  if (!res.ok) throw new AuditUnavailable(`${new URL(url).host} answered HTTP ${res.status}`);
  try {
    return await res.json();
  } catch {
    throw new AuditUnavailable(`${new URL(url).host} sent an answer that is not JSON`);
  }
}

async function getJson(url, fetchImpl, timeoutMs) {
  let res;
  try {
    res = await fetchImpl(url, { headers: { 'user-agent': 'golpo-audit' }, signal: AbortSignal.timeout(timeoutMs) });
  } catch (e) {
    throw new AuditUnavailable(`${new URL(url).host} unreachable (${e.cause?.code ?? e.message})`);
  }
  if (!res.ok) throw new AuditUnavailable(`${new URL(url).host} answered HTTP ${res.status} for ${new URL(url).pathname}`);
  return res.json();
}

const normSeverity = (s) => {
  const v = String(s ?? '').toLowerCase();
  if (v === 'moderate') return 'medium';
  return ['low', 'medium', 'high', 'critical'].includes(v) ? v : 'unrated';
};

/** Unique dependencies by ecosystem, name and version, remembering where each is used. */
function unique(deps) {
  const map = new Map();
  for (const d of deps) {
    const key = `${d.ecosystem}\0${d.name}\0${d.version}`;
    const e = map.get(key) ?? { ecosystem: d.ecosystem, name: d.name, version: d.version, scopes: new Set(), projects: new Set() };
    e.scopes.add(d.scope);
    if (d.project) e.projects.add(d.project);
    map.set(key, e);
  }
  return [...map.values()];
}

async function queryNpm(pkgs, endpoint, fetchImpl, timeoutMs) {
  // One version per name per request, so every advisory returned applies to exactly that version.
  const rounds = [];
  const seen = new Map();
  for (const p of pkgs) {
    const n = seen.get(p.name) ?? 0;
    seen.set(p.name, n + 1);
    (rounds[n] ??= []).push(p);
  }
  const found = [];
  for (const round of rounds) {
    for (let i = 0; i < round.length; i += 400) {
      const chunk = round.slice(i, i + 400);
      const body = Object.fromEntries(chunk.map((p) => [p.name, [p.version]]));
      const answer = await postJson(endpoint, body, fetchImpl, timeoutMs);
      for (const p of chunk) {
        for (const a of answer?.[p.name] ?? []) {
          found.push({ pkg: p, id: a.url ?? String(a.id), title: a.title ?? '', severity: normSeverity(a.severity) });
        }
      }
    }
  }
  return found;
}

function osvSeverity(v) {
  const db = normSeverity(v.database_specific?.severity);
  if (db !== 'unrated') return db;
  return 'unrated';
}

async function queryOsv(pkgs, base, fetchImpl, timeoutMs) {
  const found = [];
  const details = new Map();
  for (let i = 0; i < pkgs.length; i += 500) {
    const chunk = pkgs.slice(i, i + 500);
    const answer = await postJson(
      `${base}/v1/querybatch`,
      { queries: chunk.map((p) => ({ package: { name: p.name, ecosystem: OSV_ECOSYSTEM[p.ecosystem] }, version: p.version })) },
      fetchImpl,
      timeoutMs,
    );
    if (!Array.isArray(answer?.results) || answer.results.length !== chunk.length) {
      throw new AuditUnavailable('api.osv.dev sent an answer of the wrong shape');
    }
    for (const [k, r] of answer.results.entries()) {
      if (r?.next_page_token) throw new AuditUnavailable(`api.osv.dev paged the answer for ${chunk[k].name}`);
      for (const v of r?.vulns ?? []) found.push({ pkg: chunk[k], id: v.id });
    }
  }
  const out = [];
  for (const f of found) {
    if (!details.has(f.id)) details.set(f.id, await getJson(`${base}/v1/vulns/${encodeURIComponent(f.id)}`, fetchImpl, timeoutMs));
    const v = details.get(f.id);
    if (v.withdrawn) continue;
    out.push({ pkg: f.pkg, id: f.id, title: v.summary ?? '', severity: osvSeverity(v) });
  }
  return out;
}

/**
 * Runs the audit. Returns { advisories, failures, notRun, queried }:
 * `notRun` holds one message per service that could not be asked; with any, the result is never "clean".
 */
export async function auditVulnerabilities(root, policy, opts = {}) {
  const fetchImpl = opts.fetch ?? globalThis.fetch;
  const endpoints = { ...DEFAULT_ENDPOINTS, ...opts.endpoints };
  const timeoutMs = opts.timeoutMs ?? 30000;
  const pkgs = unique(collectDependencies(root, policy, opts).filter((d) => d.version && d.version !== '-' && d.version !== '?'));
  const byEco = (e) => pkgs.filter((p) => p.ecosystem === e && !(e === 'dart' && p.version === '0.0.0'));
  const advisories = [];
  const notRun = [];
  const queried = { npm: 0, dart: 0, gradle: 0 };
  const jobs = [
    ['npm', () => queryNpm(byEco('npm'), endpoints.npm, fetchImpl, timeoutMs)],
    ['dart', () => queryOsv(byEco('dart'), endpoints.osv, fetchImpl, timeoutMs)],
    ['gradle', () => queryOsv(byEco('gradle'), endpoints.osv, fetchImpl, timeoutMs)],
  ];
  for (const [eco, run] of jobs) {
    if (byEco(eco).length === 0) continue;
    try {
      advisories.push(...(await run()));
      queried[eco] = byEco(eco).length;
    } catch (e) {
      if (!(e instanceof AuditUnavailable)) throw e;
      notRun.push(`${eco}: ${e.message}`);
    }
  }
  const failures = advisories.filter((a) => FAILING.has(a.severity) || a.severity === 'unrated');
  return { advisories, failures, notRun, queried };
}

/** Text report and exit code: 0 clean, 1 high or critical (or unrated) advisories, 3 not (fully) run. */
export function renderVulnReport(result) {
  const lines = [];
  const total = Object.values(result.queried).reduce((a, b) => a + b, 0);
  lines.push(`vulnerability audit: asked about ${total} packages (npm ${result.queried.npm}, Dart ${result.queried.dart}, Gradle ${result.queried.gradle})`);
  const sorted = [...result.advisories].sort((a, b) => `${a.pkg.ecosystem}:${a.pkg.name}:${a.id}`.localeCompare(`${b.pkg.ecosystem}:${b.pkg.name}:${b.id}`));
  for (const a of sorted) {
    const fail = FAILING.has(a.severity) || a.severity === 'unrated' ? 'FAIL' : 'note';
    const where = [...a.pkg.scopes].join('/') + (a.pkg.projects.size ? `; in ${[...a.pkg.projects].join(', ')}` : '');
    lines.push(`${fail} ${a.pkg.ecosystem}:${a.pkg.name} ${a.pkg.version} (${where}): ${a.severity} ${a.id} ${a.title}`.trim());
  }
  for (const m of result.notRun) lines.push(`NOT RUN ${m}`);
  let code;
  if (result.failures.length) {
    code = 1;
    lines.push(`FAIL vulnerability audit: ${result.failures.length} advisories of high or critical severity (or unrated)${result.notRun.length ? '; part of the audit could not run' : ''}`);
  } else if (result.notRun.length) {
    code = 3;
    lines.push('NOT RUN vulnerability audit: could not ask every service, so this is NOT a clean result (needs the network)');
  } else {
    code = 0;
    lines.push(`PASS vulnerability audit: no high or critical advisories for ${total} packages`);
  }
  return { text: lines.join('\n'), code };
}

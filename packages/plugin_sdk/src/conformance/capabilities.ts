// The probes and checks of each capability. A probe calls the capability's entry points the way the
// app's gateway does (argument shapes of gateway_arguments.dart and plugin_gateway.dart: `search(query, page)`
// with `null` for the first page, `acquire(id, method, { confirmationToken })`, `pullProgress(since)` with `null`
// or UTC text); the checks then judge what came back, by the app's validators and error rules.
import {
  type ContractResult,
  issueMessage,
  rejectionMessage,
  validateAccountSummary,
  validateAcquireResult,
  validateDetails,
  validateDownloadDescriptor,
  validateMetadataResult,
  validateProgressPull,
  validatePushResult,
  validateSearchResult,
  validateSignInResult,
  validateTextDownloadDescriptor,
  validateTextSearchResult,
} from '../contracts/index.js';
import { isoTimestamp } from '../contracts/text.js';
import { HostCallRejection } from '../harness/engine.js';
import { SIGN_IN_DURING_ACQUIRE, signInCallbackUrl } from '../harness/mock-host.js';
import type { Capability } from '../manifest/parse.js';
import { getLimits } from '../policy/limits.js';
import { type CallRecord, CAPABILITY_ENTRY_POINTS, type Context, describeFault, Findings, judgeErrors, judgeLimits, judgeResult, PLUGIN_REASONS } from './core.js';
import type { CheckResult } from './types.js';

const DESCRIPTIONS = {
  'entry-points': (cap: Capability) => `The bundle exports ${CAPABILITY_ENTRY_POINTS[cap].join(', ')} as global functions`,
  'result-shape': () => "Every result passes the app's contract validators (a rejection fails, dropped fields warn)",
  'error-taxonomy': () => 'Failures are host.PluginError with auth-required, not-entitled, rate-limited or network; anything else is a plugin fault',
  limits: () => 'Calls stay within the sandbox limits: CPU budget, deadline, heap and result size',
} as const;

/** Entry points whose result the app ignores (`signOut` wipes secure storage whatever it returns or throws). */
const NO_CONTRACT: ReadonlySet<string> = new Set(['signOut']);

/** The four checks every capability has, from the calls it made. `validate` judges one call's result. */
function standardChecks(
  cap: Capability,
  ctx: Context,
  records: readonly CallRecord[],
  validate: (r: CallRecord, value: unknown) => ContractResult<unknown> | undefined,
  extraShape?: (f: Findings) => void,
): CheckResult[] {
  const entry = new Findings();
  const missing = CAPABILITY_ENTRY_POINTS[cap].filter((e) => !ctx.present.has(e));
  for (const e of missing) entry.failures.push(`${e} is not exported: the manifest declares "${cap}", which requires ${CAPABILITY_ENTRY_POINTS[cap].join(', ')}`);

  const shape = new Findings();
  for (const r of records) {
    if (r.outcome.kind === 'fault' && r.outcome.faultKind === 'missing-entry-point') continue;
    if (NO_CONTRACT.has(r.entry)) continue;
    judgeResult(r, shape, (value) => validate(r, value));
  }
  extraShape?.(shape);

  const taxonomy = new Findings();
  judgeErrors(records, taxonomy);
  const limits = new Findings();
  judgeLimits(records, limits);
  return [
    entry.result(`${cap}.entry-points`, cap, DESCRIPTIONS['entry-points'](cap)),
    shape.result(`${cap}.result-shape`, cap, DESCRIPTIONS['result-shape']()),
    taxonomy.result(`${cap}.error-taxonomy`, cap, DESCRIPTIONS['error-taxonomy']()),
    limits.result(`${cap}.limits`, cap, DESCRIPTIONS.limits()),
  ];
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** The validated value of an `ok` verdict, or undefined. */
function valueOf<T>(v: ContractResult<T> | undefined): T | undefined {
  return v?.ok === true ? v.value : undefined;
}

const okValue = (r: CallRecord): unknown => (r.outcome.kind === 'ok' ? r.outcome.value : undefined);

/** Calls a paged entry point: first page, then the validated `nextPage` token up to `pages` pages. */
async function pageThrough(
  ctx: Context,
  entry: string,
  argsFor: (token: string | null) => readonly unknown[],
  validate: (value: unknown) => ContractResult<{ readonly nextPage?: string }>,
  pages: number,
): Promise<CallRecord[]> {
  const records: CallRecord[] = [];
  let token: string | null = null;
  const tokens = new Set<string>();
  for (let page = 1; page <= pages; page++) {
    const r = await ctx.call(page === 1 ? 'first page' : `page ${page}`, entry, argsFor(token));
    records.push(r);
    if (r.outcome.kind !== 'ok') break;
    const next = valueOf(validate(r.outcome.value))?.nextPage;
    if (next === undefined || tokens.has(next)) break;
    tokens.add(next);
    token = next;
  }
  return records;
}

/** The paging judgement shared by `search` and `searchTexts`: the page argument must be honoured. */
function pagingFindings(f: Findings, entry: string, records: readonly CallRecord[], idsOf: (value: unknown) => string[], tokenOf: (value: unknown) => string | undefined): void {
  const pages = records.filter((r) => r.outcome.kind === 'ok');
  if (pages.length === 0) {
    f.skipped = true;
    return;
  }
  const first = pages[0] as CallRecord;
  if (tokenOf(okValue(first)) === undefined) {
    f.notes.push(`${entry} returned a single page: paging was not exercised (point the sample query at one with several pages to cover it)`);
    return;
  }
  const seenTokens = new Map<string, number>();
  const seenIds = new Map<string, number>();
  pages.forEach((r, i) => {
    const value = okValue(r);
    const token = tokenOf(value);
    if (token !== undefined) {
      const earlier = seenTokens.get(token);
      if (earlier !== undefined) {
        f.failures.push(`${entry}: page ${i + 1} returned the page token ${JSON.stringify(token)} that page ${earlier + 1} returned already: a caller that follows nextPage never stops`);
      }
      seenTokens.set(token, i);
    }
    const repeated = idsOf(value).filter((id) => seenIds.has(id));
    for (const id of idsOf(value)) if (!seenIds.has(id)) seenIds.set(id, i);
    if (i > 0 && repeated.length > 0) {
      f.failures.push(
        `${entry}: page ${i + 1} repeats ${repeated.length === 1 ? 'the id' : 'ids'} ${repeated.slice(0, 3).map((x) => JSON.stringify(x)).join(', ')} of an earlier page: the plugin ignores the page token it is given`,
      );
    }
  });
  if (pages.length > 1) f.notes.push(`${entry}: followed ${pages.length} pages`);
}

// ---- search ---------------------------------------------------------------------------------------

export async function runSearch(ctx: Context): Promise<{ checks: CheckResult[]; firstId: string | undefined }> {
  const { search } = ctx.config;
  const records: CallRecord[] = [];
  const paging: CallRecord[][] = [];
  const query = search.queries[0] ?? { text: 'test' };
  const validate = (value: unknown) => validateSearchResult(value, ctx.contract);
  for (const [i, q] of search.queries.entries()) {
    const pages = await pageThrough(ctx, 'search', (token) => [q, token], validate, i === 0 ? search.pages : 1);
    records.push(...pages);
    if (i === 0) paging.push(pages);
  }
  const again = await ctx.call('first page again', 'search', [query, null]);
  records.push(again);

  const first = records[0];
  const firstIds = idsOfSearch(first === undefined ? undefined : okValue(first));
  const detailsId = search.detailsId ?? firstIds[0];
  const details: CallRecord[] = [];
  if (detailsId !== undefined) details.push(await ctx.call(`details of ${detailsId}`, 'getDetails', [detailsId]));
  records.push(...details);
  const errors = await errorScenarios(ctx, 'search');
  records.push(...errors);

  const out = standardChecks(
    'search',
    ctx,
    records,
    (r, v) => (r.entry === 'getDetails' ? validateDetails(v, ctx.contract, String(r.args[0])) : validateSearchResult(v, ctx.contract)),
    (f) => {
      if (detailsId === undefined) f.warnings.push('getDetails was not exercised: the first page had no items; name an id in conformance.json (search.detailsId)');
    },
  );

  const stable = new Findings();
  const a = first === undefined || first.outcome.kind !== 'ok' ? undefined : idsOfSearch(okValue(first));
  const b = again.outcome.kind === 'ok' ? idsOfSearch(okValue(again)) : undefined;
  if (a === undefined || b === undefined) stable.skipped = true;
  else if (JSON.stringify(a) !== JSON.stringify(b)) {
    stable.failures.push(`two identical search calls returned different ids (${a.slice(0, 3).join(', ')}... then ${b.slice(0, 3).join(', ')}...): ids must be stable, the app keys the user's library on them`);
  } else stable.notes.push(`${a.length} item id(s) identical across two calls`);
  out.push(stable.result('search.stable-ids', 'search', 'The same query returns the same ids in the same order'));

  const pagingF = new Findings();
  pagingFindings(pagingF, 'search', paging[0] ?? [], idsOfSearch, (v) => (isObject(v) && typeof v['nextPage'] === 'string' ? v['nextPage'] : undefined));
  out.push(pagingF.result('search.paging', 'search', 'The page token a result names returns the next page, never the same page again'));
  return { checks: out, firstId: firstIds[0] };
}

const idsOfSearch = (value: unknown): string[] =>
  isObject(value) && Array.isArray(value['items']) ? value['items'].flatMap((i) => (isObject(i) && typeof i['id'] === 'string' ? [i['id']] : [])) : [];

// ---- source ---------------------------------------------------------------------------------------

export async function runSource(ctx: Context, fallbackId: string | undefined): Promise<CheckResult[]> {
  const id = ctx.config.source.id ?? fallbackId ?? 'conformance-book';
  const records = [await ctx.call(`download of ${id}`, 'getDownload', [id]), ...(await errorScenarios(ctx, 'source'))];
  const out = standardChecks('source', ctx, records, (_r, v) => validateDownloadDescriptor(v, ctx.contract));
  const fresh = new Findings();
  const rec = records[0] as CallRecord;
  const verdict = rec.outcome.kind === 'ok' ? validateDownloadDescriptor(rec.outcome.value, ctx.contract) : undefined;
  const descriptor = valueOf(verdict);
  if (descriptor === undefined) fresh.skipped = true;
  else if (descriptor.expiresAt !== undefined && Date.parse(descriptor.expiresAt) < ctx.host.clock.now() + getLimits().contracts.descriptorRefreshMarginMs) {
    fresh.warnings.push(`expiresAt ${descriptor.expiresAt} is within ${getLimits().contracts.descriptorRefreshMarginMs / 1000} s of now (the mock clock) or past: the app calls getDownload again before every transfer`);
  } else fresh.notes.push('the descriptor is valid for longer than the app\'s refresh margin');
  out.push(fresh.result('source.fresh-descriptor', 'source', 'A descriptor does not expire before a transfer can start (the app refreshes one that is within 60 s of expiry)'));
  return out;
}

// ---- account --------------------------------------------------------------------------------------

export interface AccountProbe {
  readonly records: CallRecord[];
  readonly acquire: { readonly first?: CallRecord; readonly again?: CallRecord; readonly other?: CallRecord; readonly noToken?: CallRecord };
  readonly sheet: { readonly requests: unknown[]; readonly problems: string[] };
  readonly signIn?: CallRecord;
  readonly afterSignIn?: CallRecord;
  readonly tokens: readonly [string, string];
}

const TOKENS = ['conformance_token_0001', 'conformance_token_0002'] as const;

const isMutating = (call: { readonly args: readonly unknown[] }): boolean => {
  const options = call.args[1];
  const method = isObject(options) && typeof options['method'] === 'string' ? options['method'].toUpperCase() : 'GET';
  return method !== 'GET' && method !== 'HEAD';
};

const mutatingRequests = (r: CallRecord | undefined): unknown[] =>
  (r?.hostCalls ?? []).filter((c) => c.member === 'fetch' && isMutating(c)).map((c) => c.args);

/** Signs in, reads the account and acquires, the way the app does it after the user's confirmation. */
export async function probeAccount(ctx: Context, sheet: AccountProbe['sheet']): Promise<AccountProbe> {
  const records: CallRecord[] = [];
  const keep = async (label: string, entry: string, args: readonly unknown[]): Promise<CallRecord> => {
    const r = await ctx.call(label, entry, args);
    records.push(r);
    return r;
  };
  await keep('before sign-in', 'getAccount', []);
  let signIn: CallRecord | undefined;
  let afterSignIn: CallRecord | undefined;
  if (ctx.config.account.signIn) {
    signIn = await keep('sign-in', 'signIn', []);
    afterSignIn = await keep('after sign-in', 'getAccount', []);
  }
  const id = ctx.config.account.acquireId ?? ctx.config.search.detailsId ?? 'conformance-book';
  const acquire = (token: string) => [id, 'credit', { confirmationToken: token }] as const;
  const first = await keep('first confirmation', 'acquire', acquire(TOKENS[0]));
  const again = await keep('same confirmation again', 'acquire', acquire(TOKENS[0]));
  const other = await keep('second confirmation', 'acquire', acquire(TOKENS[1]));
  // The host never calls acquire without a token; the plugin must not charge if it ever were.
  const noToken = await ctx.call('without a confirmation token', 'acquire', [id, 'credit', { confirmationToken: '' }]);
  return { records, acquire: { first, again, other, noToken }, sheet, ...(signIn === undefined ? {} : { signIn }), ...(afterSignIn === undefined ? {} : { afterSignIn }), tokens: TOKENS };
}

/** Signs out, then wipes secure storage as the app does, and reads the account again. */
export async function finishAccount(ctx: Context, probe: AccountProbe): Promise<CheckResult[]> {
  const signOut = await ctx.call('sign-out', 'signOut', []);
  ctx.host.secureStorage?.clear();
  const after = await ctx.call('after sign-out', 'getAccount', []);
  const records = [...probe.records, signOut, after];
  const validate = (r: CallRecord, v: unknown): ContractResult<unknown> | undefined => {
    switch (r.entry) {
      case 'getAccount':
        return validateAccountSummary(v);
      case 'signIn':
        return validateSignInResult(v);
      case 'acquire':
        return validateAcquireResult(v);
      default:
        return undefined;
    }
  };
  const out = standardChecks('account', ctx, records, validate, (f) => {
    const balanceCall = probe.afterSignIn;
    const summary = valueOf(balanceCall === undefined || balanceCall.outcome.kind !== 'ok' ? undefined : validateAccountSummary(balanceCall.outcome.value));
    if (summary?.signedIn === true && summary.creditBalance === undefined) {
      f.warnings.push('getAccount reports no creditBalance when signed in: the app compares the balance around every acquire and cannot verify the spend without it');
    }
  });

  const signInF = new Findings();
  for (const p of probe.sheet.problems) signInF.failures.push(p);
  if (ctx.host.calls.some((c) => !c.ok && c.member === 'auth.openSignIn' && isObject(c.value) && c.value['reason'] === SIGN_IN_DURING_ACQUIRE)) {
    signInF.warnings.push('acquire called host.auth.openSignIn: the app opens no sheet while a credit is spent (auth-required, reason sign-in-during-acquire); throw auth-required from acquire instead, and the app offers the sign-in and asks for a new confirmation');
  }
  if (probe.signIn === undefined) signInF.notes.push('signIn was not exercised (account.signIn is false in conformance.json)');
  else {
    const reported = probe.afterSignIn;
    const summary = reported === undefined || reported.outcome.kind !== 'ok' ? undefined : valueOf(validateAccountSummary(reported.outcome.value));
    if (probe.sheet.requests.length === 0 && probe.signIn.outcome.kind === 'ok') signInF.warnings.push('signIn never opened the sign-in sheet (host.auth.openSignIn); fine for a plugin that needs none, unusual otherwise');
    if (probe.signIn.outcome.kind !== 'ok') signInF.skipped = probe.sheet.problems.length === 0;
    else if (summary === undefined) signInF.skipped = true;
    else if (!summary.signedIn) signInF.failures.push('signIn resolved but getAccount still reports signedIn: false: the app reads the account right after a sign-in and would show the user as signed out');
    else signInF.notes.push('getAccount reports the user signed in after signIn');
  }
  out.push(signInF.result('account.sign-in', 'account', 'signIn opens the host sign-in sheet on a permissions.signIn host and leaves the account signed in'));

  const signOutF = new Findings();
  const afterSummary = after.outcome.kind === 'ok' ? valueOf(validateAccountSummary(after.outcome.value)) : undefined;
  if (signOut.outcome.kind === 'fault') signOutF.failures.push(describeFault(signOut));
  if (after.outcome.kind === 'ok') {
    if (afterSummary?.signedIn === true) signOutF.failures.push('after signOut and the wipe of secure storage that the app performs, getAccount still reports signedIn: true: the account state must come from secure storage or the store, not from memory');
    else signOutF.notes.push('getAccount reports signed out after signOut');
  } else if (after.outcome.kind === 'error' && after.outcome.code !== 'auth-required') {
    signOutF.warnings.push(`after signOut getAccount ended with ${after.outcome.code}; a signed-out account is { signedIn: false } or an auth-required error`);
  } else if (after.outcome.kind === 'fault') signOutF.skipped = true;
  out.push(signOutF.result('account.sign-out', 'account', 'After signOut and the secure-storage wipe the app performs, getAccount reports signed out'));

  const idem = new Findings();
  const a = probe.acquire;
  const firstReq = mutatingRequests(a.first);
  const normalise = (reqs: unknown[], token: string): string => JSON.stringify(reqs).split(token).join('<token>');
  if (a.first === undefined || a.first.outcome.kind !== 'ok') idem.skipped = true;
  else if (firstReq.length === 0) idem.notes.push('acquire made no charging request (a non-GET host.fetch): nothing to compare');
  else {
    if (!JSON.stringify(firstReq).includes(TOKENS[0])) {
      idem.warnings.push("the confirmation token appears in none of acquire's charging requests: use it as the store's idempotency key so a repeated call cannot charge twice");
    }
    if (a.again?.outcome.kind === 'ok' && JSON.stringify(mutatingRequests(a.again)) !== JSON.stringify(firstReq)) {
      idem.failures.push('calling acquire twice with the same confirmation token sent different charging requests: a retry could charge twice');
    }
    if (a.other?.outcome.kind === 'ok' && normalise(mutatingRequests(a.other), TOKENS[1]) !== normalise(firstReq, TOKENS[0])) {
      idem.warnings.push('a second confirmation token produced a differently shaped charging request');
    }
    if (idem.failures.length === 0) idem.notes.push(`${firstReq.length} charging request(s), identical on a repeat with the same token`);
  }
  out.push(idem.result('account.acquire-idempotency', 'account', 'The same confirmation token never charges twice: a repeated acquire sends the same charging request'));

  const noTok = new Findings();
  const charged = mutatingRequests(a.noToken);
  if (charged.length > 0) noTok.failures.push('acquire made a charging request without a confirmation token: a call without a token must not charge');
  else noTok.notes.push('acquire without a confirmation token made no charging request');
  out.push(noTok.result('account.acquire-requires-token', 'account', 'acquire does not charge a call that carries no confirmation token'));
  return out;
}

/** The sign-in sheet of the mock host: checks the request the way the app does and answers with the callback. */
export function signInSheet(options: {
  readonly pluginId: string;
  readonly signInHosts: readonly string[];
  readonly callbackQuery: string;
  readonly problems: string[];
  readonly requests: unknown[];
  /** Live mode: signs in on the real service and returns the callback address it redirected to. */
  readonly live?: (url: string) => Promise<string | undefined>;
}): (args: readonly unknown[]) => unknown {
  return async (args) => {
    const refuse = (reason: string, message: string, problem: string): never => {
      options.problems.push(problem);
      throw new HostCallRejection({ code: 'plugin-fault', reason, message });
    };
    const [request] = args;
    options.requests.push(request);
    if (args.length !== 1 || !isObject(request) || Object.keys(request).some((k) => k !== 'url' && k !== 'captureCookies')) {
      return refuse('invalid-argument', 'openSignIn takes one object with url and captureCookies', 'host.auth.openSignIn must be called with one object with only url and captureCookies');
    }
    const url = request['url'];
    const match = typeof url === 'string' ? /^https:\/\/([^/?#:@]+)(?::443)?(?:[/?#]|$)/i.exec(url) : null;
    if (typeof url !== 'string' || url.length > getLimits().signIn.signInMaxUrlChars || match === null || !options.signInHosts.includes((match[1] as string).toLowerCase())) {
      return refuse(
        'sign-in-domain-not-allowed',
        'The sign-in URL is not on a permissions.signIn host',
        `host.auth.openSignIn was given ${typeof url === 'string' ? JSON.stringify(url.slice(0, 80)) : 'a non-string url'}, which is not https on a host of permissions.signIn (${options.signInHosts.join(', ') || 'none declared'}): the app opens no sheet and the call is a plugin fault`,
      );
    }
    if (options.live !== undefined) {
      const callbackUrl = await options.live(url);
      if (callbackUrl === undefined) {
        options.problems.push('the live service did not answer the sign-in page with a form and then a redirect to the callback address (is the seeded account in live.json right?)');
        throw new HostCallRejection({ code: 'auth-required', reason: 'sign-in-unavailable', message: 'The sign-in sheet could not be completed' });
      }
      return { callbackUrl, cookies: [] };
    }
    return { callbackUrl: `${signInCallbackUrl(options.pluginId, 'store')}?${options.callbackQuery}`, cookies: [] };
  };
}

// ---- metadata -------------------------------------------------------------------------------------

export async function runMetadata(ctx: Context): Promise<CheckResult[]> {
  const records: CallRecord[] = [];
  for (const q of ctx.config.metadata.queries) {
    const args = { title: q.title, authors: [...q.authors], ...(q.isbn === undefined ? {} : { isbn: q.isbn.replace(/[- ]/g, '') }), ...(q.asin === undefined ? {} : { asin: q.asin }) };
    records.push(await ctx.call(`lookup of ${q.title}`, 'lookupMetadata', [args]));
  }
  records.push(...(await errorScenarios(ctx, 'metadata')));
  return standardChecks('metadata', ctx, records, (_r, v) => validateMetadataResult(v, ctx.contract));
}

// ---- progress-sync --------------------------------------------------------------------------------

export async function runProgress(ctx: Context): Promise<CheckResult[]> {
  const now = isoTimestamp(ctx.host.clock.now());
  const entries = ctx.config.progress.entries.map((e) => ({ bookId: e.bookId, positionSeconds: e.positionSeconds, finished: e.finished, updatedAt: e.updatedAt ?? now }));
  const since = isoTimestamp(ctx.host.clock.now() - 24 * 60 * 60 * 1000);
  const records = [
    await ctx.call('push', 'pushProgress', [entries]),
    await ctx.call('pull everything', 'pullProgress', [null]),
    await ctx.call('pull since a day ago', 'pullProgress', [since]),
    ...(await errorScenarios(ctx, 'progress-sync')),
  ];
  return standardChecks('progress-sync', ctx, records, (r, v) =>
    r.entry === 'pushProgress' ? validatePushResult(v, entries.length) : validateProgressPull(v, ctx.contract),
  );
}

// ---- texts ----------------------------------------------------------------------------------------

type TextFormat = 'epub' | 'mobi' | 'txt';

const idsOfTexts = (value: unknown): string[] =>
  isObject(value) && Array.isArray(value['items']) ? value['items'].flatMap((i) => (isObject(i) && typeof i['id'] === 'string' ? [i['id']] : [])) : [];

/** How many raw items a `searchTexts` result holds, how many the app keeps and what it dropped. */
function textPageCounts(
  value: unknown,
  verdict: ContractResult<{ readonly items: readonly unknown[] }> | undefined,
): { raw: number; kept: number; dropped: string[]; formatsDropped: number } | undefined {
  if (verdict?.ok !== true || !isObject(value) || !Array.isArray(value['items'])) return undefined;
  const dropped = verdict.issues.filter((i) => i.kind === 'item-dropped').map(issueMessage);
  const formatsDropped = verdict.issues.filter((i) => i.kind === 'field-dropped' && /\.formats\[\d+\]$/.test(i.path)).length;
  return { raw: value['items'].length, kept: verdict.value.items.length, dropped, formatsDropped };
}

export async function runTexts(ctx: Context): Promise<CheckResult[]> {
  const { texts } = ctx.config;
  const validate = (value: unknown) => validateTextSearchResult(value, ctx.contract);
  // The gateway's `encodeTextQuery`: text, then author and language when given (the language in canonical form).
  const query = {
    text: texts.query.text,
    ...(texts.query.author === undefined ? {} : { author: texts.query.author }),
    ...(texts.query.language === undefined ? {} : { language: texts.query.language }),
  };
  const pages = await pageThrough(ctx, 'searchTexts', (token) => [query, token], validate, texts.pages);
  const again = await ctx.call('first page again', 'searchTexts', [query, null]);
  const searches = [...pages, again];
  const firstValue = pages[0] === undefined ? undefined : valueOf(pages[0].outcome.kind === 'ok' ? validate(pages[0].outcome.value) : undefined);
  const downloads: { id: string; format: TextFormat }[] = [...texts.downloads];
  const sample = firstValue?.items[0];
  if (downloads.length === 0 && sample !== undefined && sample.formats[0] !== undefined) downloads.push({ id: sample.id, format: sample.formats[0].format });
  const downloadRecords: CallRecord[] = [];
  for (const d of downloads) downloadRecords.push(await ctx.call(`${d.format} of ${d.id}`, 'getTextDownload', [d.id, d.format]));
  const probe =
    texts.notOffered === undefined
      ? undefined
      : await ctx.call(`${texts.notOffered.format} of ${texts.notOffered.id}, a format it does not offer`, 'getTextDownload', [texts.notOffered.id, texts.notOffered.format]);
  const errors = await errorScenarios(ctx, 'texts');
  // The not-offered probe is judged by texts.format-request alone: it is meant to fail.
  const records = [...searches, ...downloadRecords, ...errors];

  const out = standardChecks(
    'texts',
    ctx,
    records,
    (r, v) => (r.entry === 'getTextDownload' ? validateTextDownloadDescriptor(v, ctx.contract, r.args[1] as TextFormat) : validateTextSearchResult(v, ctx.contract)),
    (f) => {
      if (downloads.length === 0) f.warnings.push('getTextDownload was not exercised: no text was found; name one in conformance.json (texts.downloads)');
    },
  );
  const pagingF = new Findings();
  pagingFindings(pagingF, 'searchTexts', pages, idsOfTexts, (v) => (isObject(v) && typeof v['nextPage'] === 'string' ? v['nextPage'] : undefined));
  out.push(pagingF.result('texts.paging', 'texts', 'The page token a result names returns the next page, never the same page again'));

  const stable = new Findings();
  const a = pages[0]?.outcome.kind === 'ok' ? idsOfTexts(okValue(pages[0])) : undefined;
  const b = again.outcome.kind === 'ok' ? idsOfTexts(okValue(again)) : undefined;
  if (a === undefined || b === undefined) stable.skipped = true;
  else if (JSON.stringify(a) !== JSON.stringify(b)) {
    stable.failures.push(
      `two identical searchTexts calls returned different ids (${a.slice(0, 3).join(', ')}... then ${b.slice(0, 3).join(', ')}...): ids must be stable, the app keys a stored text and its chapter match on them`,
    );
  } else stable.notes.push(`${a.length} text id(s) identical across two calls`);
  out.push(stable.result('texts.stable-ids', 'texts', 'The same query returns the same text ids in the same order'));

  const dropped = new Findings();
  for (const r of searches) {
    if (r.outcome.kind !== 'ok') continue;
    const counts = textPageCounts(r.outcome.value, validate(r.outcome.value));
    if (counts === undefined) continue;
    dropped.judged++;
    const where = `searchTexts (${r === again ? 'first page again' : r.label})`;
    if (counts.raw > 0 && counts.kept === 0 && counts.dropped.length > 0) {
      dropped.failures.push(
        `${where}: the app drops every one of the ${counts.raw} item(s) (${counts.dropped.slice(0, 3).join('; ')}): the user sees no result for this page. An item needs id, title, authors and at least one format of epub, mobi or txt, and no availability or price`,
      );
    } else if (counts.dropped.length > 0) {
      dropped.warnings.push(`${where}: the app drops ${counts.dropped.length} of ${counts.raw} item(s) and keeps the rest (${counts.dropped.slice(0, 3).join('; ')})`);
    }
    if (counts.formatsDropped > 0) {
      dropped.warnings.push(
        `${where}: the app removes ${counts.formatsDropped} format entr${counts.formatsDropped === 1 ? 'y' : 'ies'} (unknown format, repeated format or not an object) and keeps the text`,
      );
    }
    if (counts.dropped.length === 0 && counts.formatsDropped === 0) dropped.notes.push(`${where}: all ${counts.raw} item(s) kept`);
  }
  if (dropped.judged === 0) dropped.skipped = true;
  out.push(dropped.result('texts.dropped-items', 'texts', 'No item or format entry is dropped by the app: a malformed item is dropped alone (a warning), a page with nothing left fails'));

  out.push(formatRequestCheck(ctx, probe, texts.notOffered));

  const fresh = new Findings();
  const margin = getLimits().contracts.descriptorRefreshMarginMs;
  for (const r of downloadRecords) {
    const descriptor = valueOf(r.outcome.kind === 'ok' ? validateTextDownloadDescriptor(r.outcome.value, ctx.contract, r.args[1] as TextFormat) : undefined);
    if (descriptor === undefined) continue;
    fresh.judged++;
    if (descriptor.expiresAt !== undefined && Date.parse(descriptor.expiresAt) < ctx.host.clock.now() + margin) {
      fresh.warnings.push(
        `getTextDownload (${r.label}): expiresAt ${descriptor.expiresAt} is within ${margin / 1000} s of now (the mock clock) or past: the app calls getTextDownload again before a transfer, up to 3 times, then gives up with unavailable descriptor-expired`,
      );
    } else fresh.notes.push(`getTextDownload (${r.label}): the descriptor is valid for longer than the app's refresh margin`);
  }
  if (fresh.judged === 0) fresh.skipped = true;
  out.push(fresh.result('texts.fresh-descriptor', 'texts', 'A text descriptor does not expire before a transfer can start (the app refreshes one that is within 60 s of expiry)'));

  const rate = new Findings();
  const limited = errors.filter((r) => r.expect?.code === 'rate-limited');
  if (limited.length === 0) {
    rate.notes.push('no rate-limited scenario for searchTexts or getTextDownload: add one to conformance.json (errors, with a fixture that answers 429) to cover the mapping');
  }
  for (const r of limited) {
    // Another code or a fault is reported by texts.error-taxonomy.
    if (r.outcome.kind !== 'error' || r.outcome.code !== 'rate-limited') continue;
    rate.judged++;
    if (r.outcome.retryAfterGiven === undefined) {
      rate.warnings.push(`${r.entry} (${r.label}): rate-limited without retryAfterSeconds: the app then waits its default 60 s before calling ${r.entry} again; pass the store's Retry-After as retryAfterSeconds`);
    } else if (r.outcome.retryAfterSeconds === undefined) {
      rate.warnings.push(`${r.entry} (${r.label}): retryAfterSeconds ${String(r.outcome.retryAfterGiven)} is negative or not finite: the app drops it and waits its default 60 s`);
    } else {
      rate.notes.push(`${r.entry} (${r.label}): rate-limited, the app stops calling ${r.entry} for ${r.outcome.retryAfterSeconds} s (searchTexts and getTextDownload are shut separately)`);
    }
  }
  if (limited.length > 0 && rate.judged === 0) rate.skipped = true;
  out.push(rate.result('texts.rate-limit', 'texts', "A 429 is reported as host.PluginError rate-limited with the store's retryAfterSeconds (the app caps it and backs off per entry point)"));
  return out;
}

const FORMAT_REQUEST_DESCRIPTION = 'A format the text does not offer is answered not-entitled with reason not-found, never with another format';

/** The judgement of the `texts.notOffered` probe: a format the text lacks is `not-entitled` reason `not-found`. */
function formatRequestCheck(ctx: Context, probe: CallRecord | undefined, target: { readonly id: string; readonly format: TextFormat } | undefined): CheckResult {
  const f = new Findings();
  if (probe === undefined || target === undefined) {
    f.notes.push('not exercised: name a text and a format it does not offer in conformance.json (texts.notOffered) to cover it');
    return f.result('texts.format-request', 'texts', FORMAT_REQUEST_DESCRIPTION);
  }
  const o = probe.outcome;
  const what = `getTextDownload (${probe.label})`;
  const rule = "answer a format the text does not offer with throw host.PluginError('not-entitled', message, { reason: 'not-found' })";
  switch (o.kind) {
    case 'ok': {
      f.judged++;
      const verdict = validateTextDownloadDescriptor(o.value, ctx.contract, target.format);
      if (!verdict.ok) {
        f.failures.push(`${what} returned a descriptor the app rejects (${rejectionMessage(verdict.rejection)}): plugin-fault reason ${verdict.rejection.faultReason}. The plugin ignored the requested format; ${rule}`);
      } else {
        f.warnings.push(`${what} returned a ${target.format} descriptor although the text does not offer it: the app accepts it and the transfer is likely to fail; ${rule}`);
      }
      break;
    }
    case 'error': {
      f.judged++;
      const kept = o.origin === 'plugin' ? (PLUGIN_REASONS[o.code] ?? []).includes(o.reason ?? '') : true;
      if (o.code === 'not-entitled' && o.reason === 'not-found' && kept) f.notes.push(`${what} reported not-entitled reason not-found`);
      else if (o.code === 'not-entitled') f.warnings.push(`${what} reported not-entitled without reason "not-found": the app cannot tell a missing format from a refused one; ${rule}`);
      else f.warnings.push(`${what} reported ${o.code}; the app's answer for a format the text lacks is not-entitled reason not-found: ${rule}`);
      break;
    }
    case 'fault':
      if (o.faultKind === 'missing-entry-point' || o.faultKind === 'no-fixture') {
        f.skipped = true;
        f.notes.push(
          `${what}: no result to check (${o.faultKind}); see the check that reports it${o.faultKind === 'no-fixture' ? " (add the store's answer for this request, a 404, to the plugin's fixtures)" : ''}`,
        );
      } else {
        f.judged++;
        f.failures.push(describeFault(probe));
      }
  }
  return f.result('texts.format-request', 'texts', FORMAT_REQUEST_DESCRIPTION);
}

// ---- scenarios ------------------------------------------------------------------------------------

/** Runs the `errors` scenarios of the config that belong to `capability`. */
async function errorScenarios(ctx: Context, capability: Capability): Promise<CallRecord[]> {
  const out: CallRecord[] = [];
  for (const s of ctx.config.errors) {
    if (!CAPABILITY_ENTRY_POINTS[capability].includes(s.entry)) continue;
    out.push(await ctx.call(`expected ${s.expect.code} failure`, s.entry, s.args, s.expect));
  }
  return out;
}

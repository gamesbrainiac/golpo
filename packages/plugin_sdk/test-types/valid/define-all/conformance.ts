// (Task 1.4: the same plugin, now declared with definePlugin; every entry point is checked against its signature.)
// The conformance plugin (packages/golpo_plugin_host/test/fixtures/conformance/plugin.js) translated to
// TypeScript: every host member and every data shape the way a plugin author uses them.
import { definePlugin } from '@golpoaudio/plugin-sdk';
import type {
  AccountSummary,
  AcquireResult,
  Availability,
  BookDetails,
  BookItem,
  DownloadDescriptor,
  JsonValue,
  MetadataCandidate,
  ProgressEntry,
  PushProgressResult,
  SearchPage,
  TextDownloadDescriptor,
  TextFormat,
  TextSearchPage,
} from '@golpoaudio/plugin-sdk';

const API = 'https://api.example.org/v1';
const USER_AGENT = 'GolpoConformance/1.0 (TEST ONLY; +https://example.org/contact)';

type Book = {
  id: string;
  title: string;
  authors: string[];
  narrators?: string[];
  durationSeconds?: number;
  cover?: string;
  owned: boolean;
  credits: number;
  description?: string;
  publisher?: string;
  releaseDate?: string;
  language?: string;
  series?: { name: string; position?: number };
  chapters: { title: string; seconds?: number }[];
  sampleUrl?: string;
  sizeBytes?: number;
};

type Answer = { status: number; headers: { readonly [name: string]: string }; body: any };

function query(params: Record<string, string | number | null | undefined>): string {
  const parts: string[] = [];
  for (const key of Object.keys(params)) {
    const value = params[key];
    if (value === undefined || value === null || value === '') continue;
    parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(String(value)));
  }
  return parts.length === 0 ? '' : '?' + parts.join('&');
}

async function call(
  method: 'GET' | 'POST' | 'PUT',
  path: string,
  options: { token?: string | null; body?: JsonValue; headers?: Record<string, string> } = {},
): Promise<Answer> {
  const headers: Record<string, string> = { Accept: 'application/json', 'User-Agent': USER_AGENT };
  if (options.token) headers['Authorization'] = 'Bearer ' + options.token;
  if (options.headers) Object.assign(headers, options.headers);
  const res = await host.fetch(API + path, {
    method,
    headers,
    ...(options.body === undefined ? {} : { body: JSON.stringify(options.body) }),
  });
  let body: any = null;
  if (typeof res.body === 'string' && res.body.length > 0) {
    try {
      body = JSON.parse(res.body);
    } catch {
      body = null;
    }
  }
  host.log.debug(method + ' ' + path.split('?')[0], { status: res.status });
  return { status: res.status, headers: res.headers, body };
}

function ensure(res: Answer, what: string): Answer {
  if (res.status >= 200 && res.status < 300) return res;
  switch (res.status) {
    case 401:
      throw host.PluginError('auth-required', 'The store no longer accepts this session');
    case 402:
      throw host.PluginError('not-entitled', 'Not enough credits');
    case 404:
      throw host.PluginError('not-entitled', 'This title is no longer available', { reason: 'not-found' });
    case 429: {
      const wait = parseInt(res.headers['retry-after'] ?? '', 10);
      host.log.warn('The store asked us to slow down', { what, retryAfterSeconds: wait });
      throw host.PluginError('rate-limited', 'The store is busy', {
        retryAfterSeconds: wait > 0 ? wait : undefined,
      });
    }
  }
  if (res.status >= 500) throw host.PluginError('network', 'The store is unavailable');
  throw host.PluginError('plugin-fault', 'Unexpected answer from the store');
}

async function token(): Promise<string | null> {
  return await host.secureStorage.get('accessToken');
}

async function requireToken(): Promise<string> {
  const t = await token();
  if (!t) throw host.PluginError('auth-required', 'Sign in first');
  return t;
}

function availabilityOf(book: Book): Availability {
  if (book.owned) return 'owned';
  if (book.credits === 0) return 'free';
  return { credits: book.credits };
}

function itemOf(book: Book): BookItem {
  return {
    id: book.id,
    title: book.title,
    authors: book.authors,
    narrators: book.narrators,
    durationSeconds: book.durationSeconds,
    coverUrl: book.cover,
    availability: availabilityOf(book),
  };
}

async function search(
  q: { text: string; author?: string; narrator?: string },
  page: string | null,
): Promise<SearchPage> {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/search' +
        query({
          q: q.text,
          author: q.author,
          narrator: q.narrator,
          page,
          size: typeof settings['pageSize'] === 'number' ? settings['pageSize'] : null,
          adult: settings['adult'] ? 1 : 0,
        }),
      { token: await token() },
    ),
    'search',
  );
  const previous = await host.storage.get('searchCount');
  const searches = (typeof previous === 'number' ? previous : 0) + 1;
  await host.storage.set('searchCount', searches);
  await host.storage.set('lastSearch', { text: q.text, page: page || null, count: res.body.items.length });
  host.log.info('search', { results: res.body.items.length, more: !!res.body.next });
  const result: SearchPage = { items: (res.body.items as Book[]).map(itemOf) };
  if (res.body.next) result.nextPage = res.body.next;
  return result;
}

async function getDetails(id: string): Promise<BookDetails> {
  const res = ensure(
    await call('GET', '/books/' + encodeURIComponent(id), { token: await token() }),
    'getDetails',
  );
  const book: Book = res.body;
  const details: BookDetails = itemOf(book);
  details.description = book.description;
  details.publisher = book.publisher;
  details.releaseDate = book.releaseDate;
  details.language = book.language;
  if (book.series) details.series = { name: book.series.name, position: book.series.position };
  details.chapters = book.chapters.map((c) => ({ title: c.title, durationSeconds: c.seconds }));
  details.sampleUrl = book.sampleUrl;
  details.sizeBytes = book.sizeBytes;
  details.acquireMethods = book.owned ? [] : book.credits === 0 ? ['free'] : ['credit'];
  return details;
}

async function signIn(): Promise<void> {
  const callbackUrl = host.auth.callbackUrl;
  const result = await host.auth.openSignIn({
    url:
      'https://login.example.org/authorize' +
      query({ client_id: 'golpo-conformance', response_type: 'code', redirect_uri: callbackUrl }),
    captureCookies: [],
  });
  const code = /[?&]code=([^&#]*)/.exec(result.callbackUrl)?.[1];
  if (!code) throw host.PluginError('auth-required', 'The store sent no sign-in code');
  const res = await call('POST', '/token', { body: { code, redirectUri: callbackUrl } });
  if (res.status === 400 || res.status === 401) {
    throw host.PluginError('auth-required', 'The store refused the sign-in code');
  }
  ensure(res, 'signIn');
  await host.secureStorage.set('accessToken', res.body.accessToken);
  if (!(await host.secureStorage.get('deviceId'))) {
    await host.secureStorage.set('deviceId', 'device-' + String(Date.now()));
  }
  host.log.info('signed in');
}

async function signOut(): Promise<void> {
  const t = await token();
  if (t) {
    try {
      ensure(await call('POST', '/session/revoke', { token: t }), 'signOut');
    } catch (e) {
      if (!(e instanceof host.PluginError) || e.code !== 'auth-required') throw e;
    }
    await host.secureStorage.remove('accessToken');
  }
  host.log.info('signed out');
}

async function getAccount(): Promise<AccountSummary> {
  const t = await token();
  if (!t) return { signedIn: false };
  const res = ensure(await call('GET', '/account', { token: t }), 'getAccount');
  return {
    signedIn: true,
    displayName: res.body.name,
    creditBalance: res.body.credits,
    ownedCount: res.body.owned,
  };
}

async function acquire(
  id: string,
  method: 'credit',
  options: { confirmationToken: string },
): Promise<AcquireResult> {
  if (method !== 'credit') {
    throw host.PluginError('plugin-fault', 'Only credit acquisition is supported');
  }
  const res = ensure(
    await call('POST', '/books/' + encodeURIComponent(id) + '/acquire', {
      token: await requireToken(),
      headers: { 'Idempotency-Key': options.confirmationToken },
      body: { method: 'credit' },
    }),
    'acquire',
  );
  host.log.info('acquired', { id, status: res.body.status });
  return { status: res.body.status };
}

async function getDownload(id: string): Promise<DownloadDescriptor> {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/books/' + encodeURIComponent(id) + '/download' + query({ quality: String(settings['quality']) }),
      { token: await requireToken() },
    ),
    'getDownload',
  );
  host.log.debug('download answer', { body: res.body });
  const body = res.body;
  const descriptor: DownloadDescriptor = {
    files: body.files.map((f: { url: string; size: number; mime: string; sha256?: string; headers?: Record<string, string> }) => ({
      url: f.url,
      sizeBytes: f.size,
      mimeType: f.mime,
      sha256: f.sha256,
      headers: f.headers,
    })),
    chapters: body.chapters.map((c: { title: string; seconds?: number }) => ({
      title: c.title,
      durationSeconds: c.seconds,
    })),
    expiresAt: body.expiresAt,
  };
  if (body.key) {
    descriptor.contentKey = { scheme: body.key.scheme, key: body.key.key, iv: body.key.iv };
  }
  return descriptor;
}

async function getEncryptedDownload(): Promise<DownloadDescriptor[]> {
  return [
    {
      files: [{ url: 'https://cdn.example.org/a', sizeBytes: 100, mimeType: 'audio/mpeg' }],
      contentKey: { scheme: 'aes-256-gcm', key: 'a'.repeat(44), iv: 'b'.repeat(16) },
    },
    {
      files: [{ url: 'https://cdn.example.org/b', sizeBytes: 100, mimeType: 'audio/mpeg', iv: 'c'.repeat(24) }],
      contentKey: { scheme: 'aes-128-ctr', key: 'a'.repeat(24), perFile: true },
    },
    {
      files: [{ url: 'https://cdn.example.org/c', sizeBytes: 100, mimeType: 'audio/mpeg' }],
      contentKey: { scheme: 'aes-256-ctr', key: 'a'.repeat(44), iv: 'c'.repeat(24), perFile: false },
      expiresAt: '2030-01-01T00:00:00Z',
    },
  ];
}

async function lookupMetadata(q: {
  title: string;
  authors: string[];
  isbn?: string;
  asin?: string;
}): Promise<MetadataCandidate[]> {
  const res = ensure(
    await call(
      'GET',
      '/metadata' +
        query({
          title: q.title,
          author: q.authors.length > 0 ? q.authors[0] : undefined,
          isbn: q.isbn,
          asin: q.asin,
        }),
    ),
    'lookupMetadata',
  );
  return (res.body.matches as (Book & { score: number })[]).slice(0, 10).map((m) => ({
    ...itemOf(m),
    description: m.description,
    releaseDate: m.releaseDate,
    language: m.language,
    confidence: m.score,
  }));
}

async function pushProgress(entries: ProgressEntry[]): Promise<PushProgressResult> {
  const res = ensure(
    await call('PUT', '/progress', {
      token: await requireToken(),
      body: {
        entries: entries.map((e) => ({
          bookId: e.bookId,
          position: e.positionSeconds,
          finished: e.finished,
          updatedAt: e.updatedAt,
        })),
      },
    }),
    'pushProgress',
  );
  return { accepted: res.body.accepted };
}

async function pullProgress(since: string | null): Promise<ProgressEntry[]> {
  const res = ensure(
    await call('GET', '/progress' + query({ since }), { token: await requireToken() }),
    'pullProgress',
  );
  return (res.body.entries as { bookId: string; position: number; finished: boolean; updatedAt: string }[]).map(
    (e) => ({
      bookId: e.bookId,
      positionSeconds: e.position,
      finished: e.finished,
      updatedAt: e.updatedAt,
    }),
  );
}

async function searchTexts(
  q: { text: string; author?: string; language?: string },
  page: string | null,
): Promise<TextSearchPage> {
  const res = ensure(
    await call('GET', '/texts' + query({ q: q.text, author: q.author, language: q.language, page })),
    'searchTexts',
  );
  const result: TextSearchPage = {
    items: res.body.items.map(
      (t: { id: string; title: string; authors: string[]; language?: string; formats: { format: TextFormat; size?: number; label?: string }[] }) => ({
        id: t.id,
        title: t.title,
        authors: t.authors,
        language: t.language,
        formats: t.formats.map((f) => ({ format: f.format, sizeBytes: f.size, label: f.label })),
      }),
    ),
  };
  if (res.body.next) result.nextPage = res.body.next;
  return result;
}

async function getTextDownload(id: string, format: TextFormat): Promise<TextDownloadDescriptor> {
  const res = ensure(
    await call('GET', '/texts/' + encodeURIComponent(id) + '/download' + query({ format })),
    'getTextDownload',
  );
  return {
    file: { url: res.body.url, sizeBytes: res.body.size },
    format,
    expiresAt: res.body.expiresAt,
  };
}

export default definePlugin(
  {
    apiVersion: '1.0',
    capabilities: ['search', 'source', 'account', 'metadata', 'progress-sync', 'texts'],
    permissions: { network: ['api.example.org', 'login.example.org'], secureStorage: true, signIn: ['login.example.org'] },
  },
  {
    search,
    getDetails,
    getDownload,
    signIn,
    signOut,
    getAccount,
    acquire,
    lookupMetadata,
    pushProgress,
    pullProgress,
    searchTexts,
    getTextDownload,
  },
);

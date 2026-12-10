// TEST ONLY: the Golpo conformance fixture plugin ("Conformance Store").
//
// One well-behaved plugin, written the way a plugin author would write it,
// that implements EVERY entry point of host API 1.0 against a small mock
// store (see test/support/mock_store.dart) and uses every host service:
// host.fetch, host.storage, host.secureStorage, host.settings, host.log,
// host.auth and host.PluginError. Everything it returns stays inside the
// contracts' limits (no dropped items, no faults), so a host that handles
// this plugin must report zero contract issues for it.
//
// It is plain ES2020 in one file with no build step. The host loads it as a
// script and calls the top-level `async function` declarations below; the
// manifest (manifest.json beside this file) declares every capability, so
// every one of them must exist. test/gateway/conformance_test.dart drives it
// through the real gateway; tools/plugin-fixtures packages it as the good
// fixtures `first-party-conformance` and `unsigned-conformance`.
//
// The mock store, all on https://api.example.org/v1 (JSON, bearer token):
//   POST /token                 { code, redirectUri } -> { accessToken }
//   POST /session/revoke        -> 204
//   GET  /account               -> { name, credits, owned }
//   GET  /search?q&size&page... -> { items: [book], next? }
//   GET  /books/<id>            -> book with details
//   POST /books/<id>/acquire    Idempotency-Key header -> { status }
//   GET  /books/<id>/download   -> { files, chapters, key?, expiresAt }
//   GET  /metadata?title&...    -> { matches: [{ ...book, score }] }
//   PUT  /progress              { entries } -> { accepted }
//   GET  /progress?since        -> { entries }
//   GET  /texts?q&page          -> { items: [text], next? }
//   GET  /texts/<id>/download   ?format -> { url, size } or 404
//
// Errors follow the taxonomy: 401 is auth-required, 402, 403 and 404 are
// not-entitled (404 with reason `not-found`; the host keeps only the reasons
// of the spec's vocabulary for a plugin-made error, so the others say what
// happened in the message), 429 is rate-limited with the store's Retry-After,
// 5xx is network, and a failure to reach the store (offline, timeout,
// domain-not-allowed) is passed through untouched: host.fetch already
// rejects with a `network` error.

const PLUGIN_ID = 'test.conformance.store';
const API = 'https://api.example.org/v1';
const USER_AGENT = 'GolpoConformance/1.0 (TEST ONLY; +https://example.org/contact)';

// ---------------------------------------------------------------------------
// Helpers.

// Builds "?a=1&b=2" from an object, leaving out undefined, null and empty
// values.
function query(params) {
  const parts = [];
  for (const key of Object.keys(params)) {
    const value = params[key];
    if (value === undefined || value === null || value === '') continue;
    parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(String(value)));
  }
  return parts.length === 0 ? '' : '?' + parts.join('&');
}

// The value of query parameter `name` in `url`, or null. (There is no URL
// class in the sandbox.)
function queryParam(url, name) {
  const at = url.indexOf('?');
  if (at < 0) return null;
  for (const pair of url.slice(at + 1).split('#')[0].split('&')) {
    const eq = pair.indexOf('=');
    const key = decodeURIComponent(eq < 0 ? pair : pair.slice(0, eq));
    if (key === name) return decodeURIComponent(eq < 0 ? '' : pair.slice(eq + 1));
  }
  return null;
}

// Calls the store. Resolves to { status, headers, body } for every answer the
// store gave (body is parsed JSON or null); rejects only when no answer was
// obtained, with the host's own `network` error, which is passed through.
async function call(method, path, options) {
  options = options || {};
  const headers = { Accept: 'application/json', 'User-Agent': USER_AGENT };
  if (options.token) headers.Authorization = 'Bearer ' + options.token;
  if (options.headers) Object.assign(headers, options.headers);
  const init = { method: method, headers: headers };
  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json';
    init.body = JSON.stringify(options.body);
  }
  // Text, parsed here: an error page that is not JSON must not look like a
  // broken host.
  const res = await host.fetch(API + path, init);
  let body = null;
  if (typeof res.body === 'string' && res.body.length > 0) {
    try {
      body = JSON.parse(res.body);
    } catch (e) {
      body = null;
    }
  }
  host.log.debug(method + ' ' + path.split('?')[0], { status: res.status });
  return { status: res.status, headers: res.headers, body: body };
}

// Throws the taxonomy error for a failed answer; returns the answer when the
// status is a success.
function ensure(res, what) {
  if (res.status >= 200 && res.status < 300) return res;
  switch (res.status) {
    case 401:
      throw host.PluginError('auth-required', 'The store no longer accepts this session');
    case 402:
      throw host.PluginError('not-entitled', 'Not enough credits');
    case 403:
      throw host.PluginError('not-entitled', 'You do not own this title');
    case 404:
      throw host.PluginError('not-entitled', 'This title is no longer available', {
        reason: 'not-found',
      });
    case 429: {
      const wait = parseInt(res.headers['retry-after'], 10);
      host.log.warn('The store asked us to slow down', { what: what, retryAfterSeconds: wait });
      throw host.PluginError('rate-limited', 'The store is busy', {
        retryAfterSeconds: wait > 0 ? wait : undefined,
      });
    }
  }
  if (res.status >= 500) {
    throw host.PluginError('network', 'The store is unavailable');
  }
  throw host.PluginError('plugin-fault', 'Unexpected answer from the store');
}

async function token() {
  return await host.secureStorage.get('accessToken');
}

// The token, or auth-required when the user never signed in.
async function requireToken() {
  const t = await token();
  if (!t) {
    throw host.PluginError('auth-required', 'Sign in first');
  }
  return t;
}

// The store's price becomes the contract's availability: owned, free, or an
// exact credit cost. Prices in money are not supported.
function availabilityOf(book) {
  if (book.owned) return 'owned';
  if (book.credits === 0) return 'free';
  return { credits: book.credits };
}

function itemOf(book) {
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

// ---------------------------------------------------------------------------
// search capability.

async function search(q, page) {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/search' +
        query({
          q: q.text,
          author: q.author,
          narrator: q.narrator,
          page: page,
          size: settings.pageSize,
          region: settings.region,
          adult: settings.adult ? 1 : 0,
        }),
      { token: await token() }
    ),
    'search'
  );
  // A cursor and a counter in plugin storage: what the user searched last.
  const searches = ((await host.storage.get('searchCount')) || 0) + 1;
  await host.storage.set('searchCount', searches);
  await host.storage.set('lastSearch', {
    text: q.text,
    page: page || null,
    count: res.body.items.length,
  });
  host.log.info('search', { results: res.body.items.length, more: !!res.body.next });
  const result = { items: res.body.items.map(itemOf) };
  if (res.body.next) result.nextPage = res.body.next;
  return result;
}

async function getDetails(id) {
  const res = ensure(
    await call('GET', '/books/' + encodeURIComponent(id), { token: await token() }),
    'getDetails'
  );
  const book = res.body;
  const details = itemOf(book);
  details.description = book.description;
  details.publisher = book.publisher;
  details.releaseDate = book.releaseDate;
  details.language = book.language;
  if (book.series) details.series = { name: book.series.name, position: book.series.position };
  details.chapters = book.chapters.map(function (c) {
    return { title: c.title, durationSeconds: c.seconds };
  });
  details.sampleUrl = book.sampleUrl;
  details.sizeBytes = book.sizeBytes;
  // What can be done with the title: nothing when owned, else its method.
  details.acquireMethods = book.owned ? [] : book.credits === 0 ? ['free'] : ['credit'];
  return details;
}

// ---------------------------------------------------------------------------
// account capability.

async function signIn() {
  // The host owns the sign-in sheet. The redirect address is host.auth
  // .callbackUrl once the host provides it (host API 1.0 adds it with the
  // sign-in sheet, task 4.8); until then the documented per-plugin address
  // is used.
  const callbackUrl =
    (host.auth && host.auth.callbackUrl) || 'golpo-plugin://callback/' + PLUGIN_ID;
  const result = await host.auth.openSignIn({
    url:
      'https://login.example.org/authorize' +
      query({ client_id: 'golpo-conformance', response_type: 'code', redirect_uri: callbackUrl }),
    captureCookies: [],
  });
  const code = queryParam(result.callbackUrl, 'code');
  if (!code) {
    throw host.PluginError('auth-required', 'The store sent no sign-in code');
  }
  const res = await call('POST', '/token', { body: { code: code, redirectUri: callbackUrl } });
  if (res.status === 400 || res.status === 401) {
    throw host.PluginError('auth-required', 'The store refused the sign-in code');
  }
  ensure(res, 'signIn');
  // Tokens live in the keychain, never in plugin storage or the log. The
  // device id stays until the host wipes secure storage after sign-out.
  await host.secureStorage.set('accessToken', res.body.accessToken);
  if (!(await host.secureStorage.get('deviceId'))) {
    await host.secureStorage.set('deviceId', 'device-' + Date.now());
  }
  host.log.info('signed in');
  // Resolves to nothing: the host reads the account with getAccount.
}

async function signOut() {
  const t = await token();
  if (t) {
    try {
      ensure(await call('POST', '/session/revoke', { token: t }), 'signOut');
    } catch (e) {
      // An expired session has nothing left to revoke; anything else
      // (offline, rate limit) is reported, and the host still wipes.
      if (!e || e.code !== 'auth-required') throw e;
    }
    await host.secureStorage.remove('accessToken');
  }
  host.log.info('signed out');
}

async function getAccount() {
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

// The host calls this only after the user confirmed the exact cost, and
// passes a single-use token. The store treats it as an idempotency key, so a
// repeated call with the same token never charges twice.
async function acquire(id, method, options) {
  if (method !== 'credit') {
    throw host.PluginError('plugin-fault', 'Only credit acquisition is supported');
  }
  const confirmation = options && options.confirmationToken;
  if (typeof confirmation !== 'string' || confirmation.length === 0) {
    throw host.PluginError('plugin-fault', 'A confirmation token is required');
  }
  const res = ensure(
    await call('POST', '/books/' + encodeURIComponent(id) + '/acquire', {
      token: await requireToken(),
      headers: { 'Idempotency-Key': confirmation },
      body: { method: 'credit' },
    }),
    'acquire'
  );
  host.log.info('acquired', { id: id, status: res.body.status });
  return { status: res.body.status };
}

// ---------------------------------------------------------------------------
// source capability.

async function getDownload(id) {
  const settings = await host.settings.all();
  const res = ensure(
    await call(
      'GET',
      '/books/' + encodeURIComponent(id) + '/download' + query({ quality: settings.quality }),
      { token: await requireToken() }
    ),
    'getDownload'
  );
  // Debug logging of the answer is deliberate: the host registers the
  // descriptor's key and headers as secrets, and the conformance test checks
  // that they never show in the stored log.
  host.log.debug('download answer', { body: res.body });
  const body = res.body;
  const descriptor = {
    files: body.files.map(function (f) {
      return {
        url: f.url,
        sizeBytes: f.size,
        mimeType: f.mime,
        sha256: f.sha256,
        headers: f.headers,
      };
    }),
    chapters: body.chapters.map(function (c) {
      return { title: c.title, durationSeconds: c.seconds };
    }),
    expiresAt: body.expiresAt,
  };
  if (body.key) {
    descriptor.contentKey = { scheme: body.key.scheme, key: body.key.key, iv: body.key.iv };
  }
  return descriptor;
}

// ---------------------------------------------------------------------------
// metadata capability.

async function lookupMetadata(q) {
  const res = ensure(
    await call(
      'GET',
      '/metadata' +
        query({
          title: q.title,
          author: q.authors && q.authors.length > 0 ? q.authors[0] : undefined,
          isbn: q.isbn,
          asin: q.asin,
        })
    ),
    'lookupMetadata'
  );
  // Best match first; the host keeps at most 10.
  return res.body.matches.slice(0, 10).map(function (m) {
    const candidate = itemOf(m);
    candidate.description = m.description;
    candidate.releaseDate = m.releaseDate;
    candidate.language = m.language;
    candidate.confidence = m.score;
    return candidate;
  });
}

// ---------------------------------------------------------------------------
// progress-sync capability.

async function pushProgress(entries) {
  const res = ensure(
    await call('PUT', '/progress', {
      token: await requireToken(),
      body: {
        entries: entries.map(function (e) {
          return {
            bookId: e.bookId,
            position: e.positionSeconds,
            finished: e.finished,
            updatedAt: e.updatedAt,
          };
        }),
      },
    }),
    'pushProgress'
  );
  return { accepted: res.body.accepted };
}

async function pullProgress(since) {
  const res = ensure(
    await call('GET', '/progress' + query({ since: since }), { token: await requireToken() }),
    'pullProgress'
  );
  return res.body.entries.map(function (e) {
    return {
      bookId: e.bookId,
      positionSeconds: e.position,
      finished: e.finished,
      updatedAt: e.updatedAt,
    };
  });
}

// ---------------------------------------------------------------------------
// texts capability (companion texts: ebooks and plain text).

async function searchTexts(q, page) {
  const res = ensure(
    await call(
      'GET',
      '/texts' + query({ q: q.text, author: q.author, language: q.language, page: page })
    ),
    'searchTexts'
  );
  const result = {
    items: res.body.items.map(function (t) {
      return {
        id: t.id,
        title: t.title,
        authors: t.authors,
        language: t.language,
        formats: t.formats.map(function (f) {
          return { format: f.format, sizeBytes: f.size, label: f.label };
        }),
      };
    }),
  };
  if (res.body.next) result.nextPage = res.body.next;
  return result;
}

async function getTextDownload(id, format) {
  // An unknown id or a format the text does not have is a 404: not-found.
  const res = ensure(
    await call(
      'GET',
      '/texts/' + encodeURIComponent(id) + '/download' + query({ format: format })
    ),
    'getTextDownload'
  );
  return {
    file: { url: res.body.url, sizeBytes: res.body.size },
    format: format,
    expiresAt: res.body.expiresAt,
  };
}

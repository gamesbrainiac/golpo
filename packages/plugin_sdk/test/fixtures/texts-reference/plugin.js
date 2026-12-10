// TEST ONLY: the reference `texts` plugin of the SDK's conformance tests (TXT-403).
//
// A texts-only plugin (no `search`, no `getDownload`) written the way an author would write one: it answers
// `searchTexts` and `getTextDownload` from a tiny synthetic catalogue over `host.fetch`. The catalogue is
// https://catalogue.example.org/api (JSON); the files are served from https://files.example.org.
//
//   GET /texts?q&author&language&page   -> { items: [text], next? }
//   GET /texts/<id>/download?format     -> { url, size } or 404 when the text lacks that format
//
// Failures follow the taxonomy: 404 is not-entitled reason not-found, 429 is rate-limited with the store's
// Retry-After, 5xx is network. The conformance tests derive broken variants of this source by editing it.

const API = 'https://catalogue.example.org/api';

function query(params) {
  const parts = [];
  for (const key of Object.keys(params)) {
    const value = params[key];
    if (value === undefined || value === null || value === '') continue;
    parts.push(encodeURIComponent(key) + '=' + encodeURIComponent(String(value)));
  }
  return parts.length === 0 ? '' : '?' + parts.join('&');
}

async function call(path) {
  const res = await host.fetch(API + path, { headers: { Accept: 'application/json' } });
  let body = null;
  if (typeof res.body === 'string' && res.body.length > 0) {
    try {
      body = JSON.parse(res.body);
    } catch (e) {
      body = null;
    }
  }
  return { status: res.status, headers: res.headers, body: body };
}

function ensure(res) {
  if (res.status >= 200 && res.status < 300) return res;
  if (res.status === 404) {
    throw host.PluginError('not-entitled', 'This text is not available in that format', { reason: 'not-found' });
  }
  if (res.status === 429) {
    const wait = parseInt(res.headers['retry-after'], 10);
    throw host.PluginError('rate-limited', 'The catalogue is busy', { retryAfterSeconds: wait > 0 ? wait : undefined });
  }
  if (res.status >= 500) throw host.PluginError('network', 'The catalogue is unavailable');
  throw host.PluginError('network', 'Unexpected answer from the catalogue');
}

async function searchTexts(q, page) {
  const res = ensure(await call('/texts' + query({ q: q.text, author: q.author, language: q.language, page: page })));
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
  const res = ensure(await call('/texts/' + encodeURIComponent(id) + '/download' + query({ format: format })));
  return {
    file: { url: res.body.url, sizeBytes: res.body.size },
    format: format,
    expiresAt: res.body.expiresAt,
  };
}

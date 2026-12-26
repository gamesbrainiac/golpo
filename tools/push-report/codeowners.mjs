// Reads CODEOWNERS (the single list of guardrail files, see that file's header) and matches paths against it.
// Pattern subset: `/anchored`, `dir/`, `dir/**`, `*` (inside one path part), `**`, `?`; a pattern with no `/` except a
// trailing one matches at any depth; a pattern that names a folder covers everything in it.

const NOT_YET = /^\[not yet\]\s*/i;

/** Entries `{pattern, owners, what, notYet, line}` from the text of a CODEOWNERS file. */
export function parseCodeowners(text) {
  const entries = [];
  text.split('\n').forEach((raw, i) => {
    const hash = raw.search(/(^|\s)#/);
    const body = (hash === -1 ? raw : raw.slice(0, hash)).trim();
    if (body === '') return;
    const [pattern, ...owners] = body.split(/\s+/);
    let what = hash === -1 ? '' : raw.slice(hash).replace(/^\s*#\s*/, '').trim();
    const notYet = NOT_YET.test(what);
    what = what.replace(NOT_YET, '');
    entries.push({ pattern, owners, what, notYet, line: i + 1 });
  });
  return entries;
}

/** A RegExp for one pattern, tested against a path relative to the repository root. */
export function patternToRegExp(pattern) {
  let p = pattern;
  const anchored = p.startsWith('/') || p.slice(0, -1).includes('/');
  p = p.replace(/^\//, '');
  p = p.replace(/\/\*\*$/, '/').replace(/\/$/, '');
  let body = '';
  for (let i = 0; i < p.length; i++) {
    const c = p[i];
    if (c === '*' && p[i + 1] === '*') {
      body += '.*';
      i++;
      if (p[i + 1] === '/') i++;
    } else if (c === '*') body += '[^/]*';
    else if (c === '?') body += '[^/]';
    else body += c.replace(/[.+^${}()|[\]\\]/g, '\\$&');
  }
  return new RegExp(`^${anchored ? '' : '(?:.*/)?'}${body}(?:/.*)?$`);
}

/** The last entry that matches `path` (the GitHub rule: the last matching line wins), or null. */
export function ownerOf(entries, path) {
  let hit = null;
  for (const e of entries) if (patternToRegExp(e.pattern).test(path)) hit = e;
  return hit;
}

/** Entries that are not marked `[not yet]` and match none of `files`. */
export function unmatched(entries, files) {
  return entries.filter((e) => !e.notYet && !files.some((f) => patternToRegExp(e.pattern).test(f)));
}

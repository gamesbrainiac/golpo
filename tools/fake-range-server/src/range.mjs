// Parsing of a single HTTP byte range (RFC 9110 section 14.1.2).

/**
 * Parses a `Range` header against a file of `size` bytes.
 * Returns {kind: 'none'} when there is no usable header (absent, another unit or several ranges: the
 * response is then the whole file), {kind: 'range', start, end} (end inclusive) or {kind: 'unsatisfiable'}.
 */
export function parseRange(header, size) {
  if (header === undefined || header === '') return { kind: 'none' };
  const m = /^bytes=(.*)$/i.exec(header.trim());
  if (!m || m[1].includes(',')) return { kind: 'none' };
  const spec = /^(\d*)-(\d*)$/.exec(m[1].trim());
  if (!spec || (spec[1] === '' && spec[2] === '')) return { kind: 'none' };
  if (spec[1] === '') {
    const suffix = Number(spec[2]);
    if (suffix === 0 || size === 0) return { kind: 'unsatisfiable' };
    return { kind: 'range', start: Math.max(0, size - suffix), end: size - 1 };
  }
  const start = Number(spec[1]);
  const end = spec[2] === '' ? size - 1 : Math.min(Number(spec[2]), size - 1);
  if (start >= size || (spec[2] !== '' && Number(spec[2]) < start)) return { kind: 'unsatisfiable' };
  return { kind: 'range', start, end };
}

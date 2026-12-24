// The forms in which an API key could be smuggled to another host (DBR-408): raw, percent-encoded, form-encoded
// (`+` for a space), base64 and base64url (the key alone or embedded at any byte offset) and hex, lower and upper.
// `containsKey` is the one check the route's request guard and its message replacement both use.
import { encodeQueryValue } from '../text.js';

const B64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** UTF-8 bytes of `text` read back from its percent encoding. */
function bytesOf(text: string): number[] {
  const out: number[] = [];
  for (const part of encodeQueryValue(text).split(/(%[0-9A-F]{2})/)) {
    if (/^%[0-9A-F]{2}$/.test(part)) out.push(parseInt(part.slice(1), 16));
    else for (const ch of part) out.push(ch.charCodeAt(0));
  }
  return out;
}

/** Base64 (no padding) of `pad` zero bytes then `bytes`, minus the characters that depend on neighbours. */
function base64Inside(bytes: number[], pad: number): string {
  const all = [...new Array<number>(pad).fill(0), ...bytes];
  let out = '';
  for (let i = 0; i < all.length; i += 3) {
    const n = ((all[i] as number) << 16) | ((all[i + 1] ?? 0) << 8) | (all[i + 2] ?? 0);
    const chars = Math.min(4, all.length - i + 1);
    out += [18, 12, 6, 0].slice(0, chars).map((s) => B64[(n >> s) & 63]).join('');
  }
  const head = [0, 2, 3][pad] as number;
  const tail = all.length % 3 === 0 ? 0 : 1;
  return out.slice(head, out.length - tail);
}

/** Every form of `key` the guard looks for. An empty key has none. */
export function keyForms(key: string): string[] {
  if (key === '') return [];
  const bytes = bytesOf(key);
  const hex = bytes.map((b) => (b < 16 ? '0' : '') + b.toString(16)).join('');
  const forms = [key, encodeQueryValue(key), encodeQueryValue(key).replace(/%20/g, '+'), hex, hex.toUpperCase()];
  forms.push(encodeQueryValue(key).toLowerCase());
  for (const pad of [0, 1, 2]) {
    const b64 = base64Inside(bytes, pad);
    forms.push(b64, b64.replace(/\+/g, '-').replace(/\//g, '_'));
  }
  return [...new Set(forms.filter((f) => f !== ''))];
}

/** True when `text` holds `key` in any form. */
export function containsKey(text: string, key: string): boolean {
  return keyForms(key).some((form) => text.includes(form));
}

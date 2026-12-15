import { existsSync, statSync } from 'node:fs';
import { dirname, extname, relative, resolve } from 'node:path';
import MarkdownIt, { type MarkdownIt as Parser, type Token } from 'markdown-it';
import type { Diagnostics } from './diagnostics.js';
import { escapeHtml } from './escape.js';
import type { SourceLine } from './includes.js';
import { type Layout, hrefFrom, htmlNameOf, isInside, labelOf, toPosix } from './paths.js';

/** An image copied into the output: `from` is the source file, `to` its path under the output (docs-relative). */
export interface Asset {
  readonly from: string;
  readonly to: string;
}

export interface RenderedBody {
  readonly html: string;
  readonly assets: readonly Asset[];
}

/** Token types the converter supports. Anything else is refused with its location. */
const SUPPORTED = new Set<string>([
  'paragraph_open', 'paragraph_close',
  'heading_open', 'heading_close',
  'fence', 'code_block',
  'bullet_list_open', 'bullet_list_close', 'ordered_list_open', 'ordered_list_close',
  'list_item_open', 'list_item_close',
  'blockquote_open', 'blockquote_close',
  'hr',
  'table_open', 'table_close', 'thead_open', 'thead_close', 'tbody_open', 'tbody_close',
  'tr_open', 'tr_close', 'th_open', 'th_close', 'td_open', 'td_close',
  'inline',
  'text', 'text_special', 'softbreak', 'hardbreak', 'code_inline',
  'em_open', 'em_close', 'strong_open', 'strong_close',
  'link_open', 'link_close', 'image',
]);

const UNSUPPORTED_NAMES: Readonly<Record<string, string>> = {
  s_open: 'strikethrough',
  s_close: 'strikethrough',
  html_block: 'raw HTML block',
  html_inline: 'raw HTML',
};

const IMAGE_EXTENSIONS = new Set(['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg']);
/** A URL with a scheme (https:, mailto:) or a protocol-relative one. */
export const EXTERNAL = /^([a-z][a-z0-9+.-]*:|\/\/)/i;

export function createParser(): Parser {
  const md = new MarkdownIt({ html: false, linkify: false, typographer: false });
  // Code is escaped by hand so that the info string and the code are always escaped the same way.
  const codeRule = (tokens: readonly Token[], index: number): string => {
    const token = tokens[index];
    if (!token) return '';
    const lang = token.info.trim().split(/\s+/)[0] ?? '';
    const cls = lang === '' ? '' : ` class="language-${escapeHtml(lang)}"`;
    const code = escapeHtml(token.content.replace(/\n$/, ''));
    return `<pre tabindex="0"><code${cls}>${code}</code></pre>\n`;
  };
  md.renderer.rules.fence = (tokens, index) => codeRule(tokens, index);
  md.renderer.rules.code_block = (tokens, index) => codeRule(tokens, index);
  // A wide table scrolls inside its own focusable box, so a phone-width page does not scroll sideways.
  md.renderer.rules.table_open = (tokens, index, options, _env, self) =>
    `<div class="table-wrap" tabindex="0">${self.renderToken(tokens, index, options)}`;
  md.renderer.rules.table_close = (tokens, index, options, _env, self) =>
    `${self.renderToken(tokens, index, options)}</div>\n`;
  return md;
}

function safeDecode(path: string): string {
  try {
    return decodeURI(path);
  } catch {
    return path;
  }
}

/** The id a heading text gets; the one slug function of the build, the generators and the link check. */
export function slugOf(text: string): string {
  return (
    text
      .normalize('NFKD')
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s-]/gu, '')
      .trim()
      .replace(/\s+/g, '-') || 'section'
  );
}

/** Gives the ids of one page's headings in order: the slug, then `-1`, `-2` for a repeated one. */
export function idAllocator(): (base: string) => string {
  const used = new Set<string>();
  return (base) => {
    let id = base;
    for (let n = 1; used.has(id); n++) id = `${base}-${n}`;
    used.add(id);
    return id;
  };
}

/** The ids the build gives the headings of a page (its top-level `heading_open` tokens, in order). */
export function headingIdsOf(tokens: readonly Token[]): Set<string> {
  const uniqueId = idAllocator();
  const ids = new Set<string>();
  tokens.forEach((token, index) => {
    if (token.type === 'heading_open') ids.add(uniqueId(slugOf(tokens[index + 1]?.content ?? '')));
  });
  return ids;
}

/**
 * Converts the expanded lines of one page to HTML. Checks every token against the supported syntax, rewrites
 * links to other pages and images to output paths, and gives headings stable ids. Problems go to `diag`;
 * the caller writes nothing when there are any.
 */
export function renderBody(page: string, lines: readonly SourceLine[], layout: Layout, diag: Diagnostics): RenderedBody {
  const md = createParser();
  const first = lines[0];
  if (first === undefined) return { html: '', assets: [] };
  const tokens = md.parse(lines.map((line) => line.text).join('\n'), {});
  const assets = new Map<string, Asset>();
  const uniqueId = idAllocator();

  const rewriteLink = (token: Token, here: SourceLine): void => {
    const href = String(token.attrGet('href') ?? '');
    if (href === '' || href.startsWith('#') || EXTERNAL.test(href)) return;
    const fail = (reason: string): void => {
      diag.add(here.label, here.line, `link "${href}" ${reason}`);
    };
    const hash = href.indexOf('#');
    const pathPart = hash < 0 ? href : href.slice(0, hash);
    const fragment = hash < 0 ? '' : href.slice(hash);
    if (pathPart.startsWith('/')) return fail('must be relative to the page');
    const target = resolve(dirname(here.abs), safeDecode(pathPart));
    if (!isInside(layout.docsDir, target)) return fail('points outside docs/plugins');
    if (extname(target).toLowerCase() !== '.md') {
      return fail('must point to a Markdown page under docs/plugins (only pages and images can be linked)');
    }
    if (!existsSync(target)) return fail(`points to a missing page (${labelOf(layout, target)})`);
    const targetPage = toPosix(relative(layout.docsDir, target));
    token.attrSet('href', hrefFrom(page, htmlNameOf(targetPage)) + fragment);
  };

  const rewriteImage = (token: Token, here: SourceLine): void => {
    const src = String(token.attrGet('src') ?? '');
    const fail = (reason: string): void => {
      diag.add(here.label, here.line, `image "${src}" ${reason}`);
    };
    if (token.content.trim() === '') return fail('has no alt text');
    if (EXTERNAL.test(src)) return fail('is external: the built pages load no external resources');
    const pathPart = (src.split(/[?#]/)[0] ?? '');
    const target = resolve(dirname(here.abs), safeDecode(pathPart));
    if (!isInside(layout.docsDir, target)) return fail('must be a file under docs/plugins');
    if (!IMAGE_EXTENSIONS.has(extname(target).toLowerCase())) {
      return fail('must be a png, jpg, gif, webp or svg file');
    }
    if (!existsSync(target) || !statSync(target).isFile()) return fail('does not exist');
    const to = toPosix(relative(layout.docsDir, target));
    assets.set(to, { from: target, to });
    token.attrSet('src', hrefFrom(page, to));
  };

  const walk = (list: readonly Token[], fallback: SourceLine): void => {
    list.forEach((token, index) => {
      const here = token.map ? (lines[token.map[0]] ?? fallback) : fallback;
      // A construct is reported once, at its opening token.
      if (!SUPPORTED.has(token.type) && !token.type.endsWith('_close')) {
        const name = UNSUPPORTED_NAMES[token.type] ?? token.type;
        diag.add(here.label, here.line, `unsupported Markdown syntax: ${name}`);
      }
      if (token.type === 'heading_open') {
        const text = list[index + 1]?.content ?? '';
        token.attrSet('id', uniqueId(slugOf(text)));
      } else if (token.type === 'link_open') {
        rewriteLink(token, here);
      } else if (token.type === 'image') {
        rewriteImage(token, here);
      }
      if (token.children) walk(token.children, here);
    });
  };

  walk(tokens, first);
  return { html: md.renderer.render(tokens, md.options, {}), assets: [...assets.values()] };
}

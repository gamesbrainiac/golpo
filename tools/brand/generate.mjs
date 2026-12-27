#!/usr/bin/env node
// Regenerates every app icon file from docs/brand/logo.svg (a copy lives in tools/brand/logo.svg):
//   node tools/brand/generate.mjs            write all files (needs Chrome or Chromium for the PNGs)
//   node tools/brand/generate.mjs --vectors  write only the vector drawables and XML (no browser)
//   node tools/brand/generate.mjs --preview out.png   also write the contact sheet of masks and sizes
// Also `make brand-icons`. The PNGs come from headless Chrome (the same browser the plugin docs accessibility check
// uses; set GOLPO_CHROME to its path to override the search). No dependency is added.
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { homedir, tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { DOCS_SVG, REPO_ROOT, SOURCE_SVG, outputs } from './lib.mjs';
import { dropAlpha } from './png.mjs';
import { previewHtml } from './preview.mjs';

export function findChrome() {
  const fromEnv = process.env.GOLPO_CHROME;
  if (fromEnv) return existsSync(fromEnv) ? fromEnv : undefined;
  const candidates = [
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/usr/bin/google-chrome',
    '/usr/bin/google-chrome-stable',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
  ];
  const found = candidates.find((p) => existsSync(p));
  if (found) return found;
  for (const root of [join(homedir(), 'Library/Caches/ms-playwright'), join(homedir(), '.cache/ms-playwright')]) {
    if (!existsSync(root)) continue;
    for (const dir of readdirSync(root).filter((d) => d.startsWith('chromium-')).sort().reverse()) {
      for (const rel of [
        'chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
        'chrome-mac-x64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing',
        'chrome-linux/chrome',
      ]) {
        if (existsSync(join(root, dir, rel))) return join(root, dir, rel);
      }
    }
  }
  return undefined;
}

export function shoot(chrome, html, width, height, tmp, name) {
  const page = join(tmp, `${name}.html`);
  const shot = join(tmp, `${name}.png`);
  writeFileSync(page, html);
  const r = spawnSync(
    chrome,
    ['--headless=new', '--disable-gpu', '--hide-scrollbars', '--default-background-color=00000000', '--force-device-scale-factor=1', `--window-size=${width},${height}`, `--screenshot=${shot}`, `file://${page}`],
    { encoding: 'utf8' },
  );
  if (!existsSync(shot)) throw new Error(`Chrome produced no picture for ${name}: ${r.stderr}`);
  return readFileSync(shot);
}

const page = (svg) => `<!doctype html><html><body style="margin:0;background:transparent">${svg}</body></html>`;

function write(path, data) {
  const abs = join(REPO_ROOT, path);
  mkdirSync(dirname(abs), { recursive: true });
  writeFileSync(abs, data);
}

export function main(argv) {
  const vectorsOnly = argv.includes('--vectors');
  const previewAt = argv.includes('--preview') ? argv[argv.indexOf('--preview') + 1] : undefined;
  if (readFileSync(SOURCE_SVG, 'utf8') !== readFileSync(DOCS_SVG, 'utf8')) {
    copyFileSync(DOCS_SVG, SOURCE_SVG);
    console.log('tools/brand/logo.svg updated from docs/brand/logo.svg');
  }
  let chrome;
  const tmp = mkdtempSync(join(tmpdir(), 'golpo-brand-'));
  try {
    if (!vectorsOnly || previewAt) {
      chrome = findChrome();
      if (!chrome) throw new Error('no Chrome or Chromium found (set GOLPO_CHROME); use --vectors to skip the pictures');
    }
    let n = 0;
    for (const f of outputs()) {
      if (f.kind === 'text') write(f.path, f.text);
      else if (!vectorsOnly) {
        let png = shoot(chrome, page(f.svg), f.size, f.size, tmp, `i${n++}`);
        if (!f.alpha) png = dropAlpha(png);
        write(f.path, png);
      } else continue;
      console.log('wrote', f.path);
    }
    if (previewAt) {
      const { html, width, height } = previewHtml();
      writeFileSync(previewAt, shoot(chrome, html, width, height, tmp, 'preview'));
      console.log('wrote', previewAt);
    }
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === `file://${process.argv[1]}`) main(process.argv.slice(2));

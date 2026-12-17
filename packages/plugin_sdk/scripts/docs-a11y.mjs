// Entry of `npm run test:docs-a11y`. Opens every built page in docs-dist/ (built just before by the script) in a
// headless Chrome and checks accessibility, offline: axe-core (all rules, including colour contrast) in the light and
// dark theme at desktop, 200% zoom (a 640 CSS pixel wide window) and phone sizes, plus alt text, heading order, the
// skip link and horizontal overflow. No rule is disabled. The browser is one already on the machine, never
// downloaded: set GOLPO_CHROME to its executable to override the search.
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';
import { chromium } from 'playwright-core';

const packageRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const distDir = resolve(packageRoot, 'docs-dist');
const axeSource = readFileSync(createRequire(import.meta.url).resolve('axe-core/axe.min.js'), 'utf8');

function findChrome() {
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
  const cache = join(homedir(), 'Library/Caches/ms-playwright');
  const linuxCache = join(homedir(), '.cache/ms-playwright');
  for (const root of [cache, linuxCache]) {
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

function htmlFiles(dir) {
  return readdirSync(dir)
    .flatMap((name) => {
      const full = join(dir, name);
      return statSync(full).isDirectory() ? htmlFiles(full) : full.endsWith('.html') ? [full] : [];
    })
    .sort();
}

const themes = ['light', 'dark'];
const viewports = [
  { name: 'desktop', width: 1280, height: 800 },
  { name: '200% zoom', width: 640, height: 400 },
  { name: 'phone', width: 375, height: 667, isMobile: true, deviceScaleFactor: 2 },
];

/** Page-structure checks that run in the page; returns a list of problem strings. */
function structureProblems() {
  const problems = [];
  const levels = [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].map((h) => Number(h.tagName[1]));
  if (levels.filter((l) => l === 1).length !== 1) problems.push(`expected exactly one h1, found ${levels.filter((l) => l === 1).length}`);
  levels.forEach((l, i) => {
    if (i === 0 ? l !== 1 : l > levels[i - 1] + 1) problems.push(`heading order jumps to h${l} after ${i === 0 ? 'nothing' : `h${levels[i - 1]}`}`);
  });
  for (const img of document.querySelectorAll('img')) {
    if (!img.hasAttribute('alt')) problems.push(`img without alt: ${img.getAttribute('src')}`);
    else if (img.getAttribute('alt').trim() === '' && img.getAttribute('role') !== 'presentation' && img.getAttribute('aria-hidden') !== 'true') {
      problems.push(`img with empty alt but not marked decorative: ${img.getAttribute('src')}`);
    }
  }
  for (const svg of document.querySelectorAll('svg')) {
    if (!svg.hasAttribute('aria-hidden') && !svg.hasAttribute('aria-label') && !svg.querySelector('title')) problems.push('svg without a name or aria-hidden');
  }
  if (!document.documentElement.lang) problems.push('html has no lang');
  if (!document.title.trim()) problems.push('page has no title');
  if (document.querySelectorAll('main').length !== 1) problems.push('expected exactly one main landmark');
  return problems;
}

/** Page-level scroll: the document itself must not scroll sideways (wide code and tables scroll in their own box). */
function overflowProblems() {
  const el = document.scrollingElement;
  return el.scrollWidth > el.clientWidth + 1 ? [`page scrolls horizontally (${el.scrollWidth}px content in ${el.clientWidth}px window)`] : [];
}

async function checkSkipLink(page) {
  const problems = [];
  await page.keyboard.press('Tab');
  const first = await page.evaluate(() => {
    const a = document.activeElement;
    const r = a.getBoundingClientRect();
    return { cls: a.className, href: a.getAttribute('href'), visible: r.top >= 0 && r.left >= 0 && r.width > 0 && r.height > 0 };
  });
  if (first.cls !== 'skip-link') problems.push(`first Tab stop is not the skip link (${first.cls || 'no class'})`);
  if (!first.visible) problems.push('skip link is not visible when focused');
  const target = first.href?.startsWith('#') ? first.href.slice(1) : '';
  if (!target || !(await page.evaluate((id) => Boolean(document.getElementById(id)), target))) problems.push(`skip link target ${first.href} does not exist`);
  else if ((await page.evaluate((id) => document.getElementById(id).tagName, target)) !== 'MAIN') problems.push('skip link target is not the main landmark');
  return problems;
}

const executablePath = findChrome();
if (!executablePath) {
  console.error('docs a11y: no Chrome or Chromium found on this machine (searched the usual install paths and the Playwright cache). Install one or set GOLPO_CHROME to its executable; this check never downloads a browser.');
  process.exit(1);
}
const files = existsSync(distDir) ? htmlFiles(distDir) : [];
if (files.length === 0) {
  console.error(`docs a11y: no built pages in ${distDir}; run npm run docs:build first.`);
  process.exit(1);
}

const failures = [];
const browser = await chromium.launch({ executablePath, args: ['--allow-file-access-from-files'] });
try {
  for (const theme of themes) {
    for (const vp of viewports) {
      const context = await browser.newContext({
        colorScheme: theme,
        viewport: { width: vp.width, height: vp.height },
        isMobile: vp.isMobile ?? false,
        hasTouch: vp.isMobile ?? false,
        deviceScaleFactor: vp.deviceScaleFactor ?? 1,
        offline: true,
      });
      const page = await context.newPage();
      for (const file of files) {
        const label = `${relative(distDir, file)} [${theme}, ${vp.name}]`;
        const fail = (msg) => failures.push(`${label}: ${msg}`);
        await page.goto(pathToFileURL(file).href);
        if (vp.name === 'desktop' && theme === 'light') {
          for (const p of await checkSkipLink(page)) fail(p);
        }
        for (const p of await page.evaluate(structureProblems)) fail(p);
        for (const p of await page.evaluate(overflowProblems)) fail(p);
        await page.evaluate(axeSource);
        const result = await page.evaluate(() => globalThis.axe.run(document, { resultTypes: ['violations'] }));
        for (const v of result.violations) {
          for (const node of v.nodes) fail(`axe ${v.id} (${v.impact}): ${v.help}: ${node.target.join(' ')}: ${node.failureSummary?.replace(/\s+/g, ' ')}`);
        }
      }
      await context.close();
    }
  }
} finally {
  await browser.close();
}

if (failures.length > 0) {
  console.error(`docs a11y: ${failures.length} problem(s)\n${failures.map((f) => `  ${f}`).join('\n')}`);
  process.exitCode = 1;
} else {
  console.log(`docs a11y: ${files.length} pages, ${themes.length} themes, ${viewports.length} viewports, no violations (${executablePath})`);
}

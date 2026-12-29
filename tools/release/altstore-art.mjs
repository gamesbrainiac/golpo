// Placeholder screenshots of the AltStore source (add-open-distribution task 3.6).
//   node tools/release/altstore-art.mjs           (or: make altstore-art)
// Writes tools/release/altstore/screenshot-1.png .. -3.png: plain brand pictures (the open edition's icon on its teal
// ground, one true sentence each). They are NOT screens of the app and say so in a footer line. The owner replaces
// them with real screenshots (see tools/release/altstore/README.md). The icon itself comes from the brand generator
// (node tools/brand/generate.mjs). Needs Chrome or Chromium, like the brand generator; no dependency, no network.
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findChrome, shoot } from '../brand/generate.mjs';
import { composeSvg, groundColour } from '../brand/lib.mjs';
import { dropAlpha } from '../brand/png.mjs';
import { writePlaceholders } from './art-publish.mjs';

export const ART = join(dirname(fileURLToPath(import.meta.url)), 'altstore');
export const SHOT_SIZE = { width: 1290, height: 2796 };
export const CAPTIONS = [
  ['Your audiobooks,', 'your own files'],
  ['Optional plugins,', 'your choice'],
  ['AirPlay to your', 'speakers'],
];
export const FOOTER = 'Placeholder picture, not a screen of the app';

export function shotHtml(lines) {
  const logo = composeSvg({ edition: 'open', ground: 'rounded', size: 420 });
  return `<!doctype html><html><body style="margin:0;width:${SHOT_SIZE.width}px;height:${SHOT_SIZE.height}px;background:${groundColour('open')};
font-family:-apple-system,'Helvetica Neue',Arial,sans-serif;color:#FFF4DC;display:flex;flex-direction:column;align-items:center;justify-content:center">
<div>${logo}</div>
<div style="margin-top:160px;font-size:120px;font-weight:700;text-align:center;line-height:1.2">${lines[0]}<br>${lines[1]}</div>
<div style="position:absolute;bottom:140px;font-size:46px;opacity:.8">${FOOTER}</div></body></html>`;
}

export function main() {
  const chrome = findChrome();
  if (!chrome) throw new Error('no Chrome or Chromium found (set GOLPO_CHROME)');
  const tmp = mkdtempSync(join(tmpdir(), 'golpo-altstore-art-'));
  try {
    mkdirSync(ART, { recursive: true });
    const made = CAPTIONS.map((lines, i) => {
      const png = dropAlpha(shoot(chrome, shotHtml(lines), SHOT_SIZE.width, SHOT_SIZE.height, tmp, `s${i}`));
      writeFileSync(join(ART, `screenshot-${i + 1}.png`), png);
      console.log(`wrote tools/release/altstore/screenshot-${i + 1}.png`);
      return { name: `screenshot-${i + 1}.png`, bytes: png };
    });
    // the release step refuses these pictures by their hash until the owner replaces them or deletes a line
    writePlaceholders(made);
    console.log('wrote tools/release/altstore/placeholders.sha256');
  } finally {
    rmSync(tmp, { recursive: true, force: true });
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) main();

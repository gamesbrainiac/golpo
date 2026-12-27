// Pure functions of the app icon pipeline (FND-724): no Chrome, no file writes, so the tests can run them anywhere.
// The one drawing is tools/brand/logo.svg (a copy of docs/brand/logo.svg): a 512x512 rounded square ground, then the
// artwork (book, headphones, face). Everything the app ships as an icon is derived from it:
//   - Android adaptive layers as vector drawables (foreground, monochrome) and the legacy PNG masters,
//   - the iOS 1024 px icon (opaque, square: iOS rounds it),
//   - for the "open" edition, the same drawing in a second palette so the two installs differ on a home screen.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

export const BRAND_DIR = dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = join(BRAND_DIR, '..', '..');
export const SOURCE_SVG = join(BRAND_DIR, 'logo.svg');
export const DOCS_SVG = join(REPO_ROOT, 'docs', 'brand', 'logo.svg');

export const readSource = () => readFileSync(SOURCE_SVG, 'utf8');

const GROUND_TAG = /^<svg[^>]*>\s*<rect [^>]*fill="#F7AE33"\/>/;

/** Splits the source into the ground colour tag and the artwork markup. */
export function splitSource(svg) {
  const m = GROUND_TAG.exec(svg.trim());
  if (!m) throw new Error('logo.svg: the first element must be the full-size ground <rect ... fill="#F7AE33"/>');
  const art = svg.trim().slice(m[0].length).replace(/<\/svg>\s*$/, '').trim();
  return { art };
}

// Palettes. `store` is the drawing as drawn. `open` keeps contrast with swapped grounds: teal ground, marigold book,
// cream headband, ink face. Each replacement must find its text in the artwork, so a change of the drawing that
// breaks this fails loudly instead of producing a wrong icon.
const PALETTES = {
  store: { ground: '#F7AE33', swaps: [] },
  open: {
    ground: '#0E6B5E',
    swaps: [
      ['<rect x="136" y="112" width="250" height="304" rx="34" fill="#0E6B5E"/>', '<rect x="136" y="112" width="250" height="304" rx="34" fill="#F7AE33"/>'],
      ['stroke="#1B2233" stroke-width="26"', 'stroke="#FFF4DC" stroke-width="26"'],
      ['<g fill="#FFF4DC"><circle', '<g fill="#1B2233"><circle'],
      ['stroke="#FFF4DC" stroke-width="14"', 'stroke="#1B2233" stroke-width="14"'],
    ],
  },
};
export const EDITIONS = Object.keys(PALETTES);

// The open edition's badge (OPN-106): a cream disc with an ink rim and an ink plus, in the lower left corner, where the
// drawing is emptiest (no face, no headphones, no bookmark). The drawing is drawn at OPEN_ART_SCALE about its centre to
// make room, never redrawn or recoloured. The badge is a SHAPE the store icon lacks (a disc with a plus), so it does not
// rely on colour; it has a ring of the ground colour round it so it stays apart from the book. The disc and the ring lie
// inside the 216 unit circle of ART_RADIUS, so they stay inside the 66 dp safe circle of every Android mask.
export const OPEN_ART_SCALE = 0.82;
export const BADGE = { x: 168, y: 374, r: 58, ring: 11, rim: 8, arm: 32, half: 11 };
const BADGE_CREAM = '#FFF4DC';
const BADGE_INK = '#1B2233';
export const plusPath = ({ x, y, arm, half }) =>
  `M${x - half},${y - arm}H${x + half}V${y - half}H${x + arm}V${y + half}H${x + half}V${y + arm}H${x - half}V${y + half}H${x - arm}V${y - half}H${x - half}Z`;
export const openBadge = () =>
  `<circle cx="${BADGE.x}" cy="${BADGE.y}" r="${BADGE.r + BADGE.ring}" fill="${PALETTES.open.ground}"/>` +
  `<circle cx="${BADGE.x}" cy="${BADGE.y}" r="${BADGE.r}" fill="${BADGE_CREAM}" stroke="${BADGE_INK}" stroke-width="${BADGE.rim}"/>` +
  `<path d="${plusPath(BADGE)}" fill="${BADGE_INK}"/>`;
const scaleTransform = () =>
  `translate(${num(ART_CENTRE.x * (1 - OPEN_ART_SCALE))} ${num(ART_CENTRE.y * (1 - OPEN_ART_SCALE))}) scale(${OPEN_ART_SCALE})`;

/** The recoloured drawing of an edition, without the badge or any scaling. */
export function paletteArt(edition, art) {
  const p = PALETTES[edition];
  if (!p) throw new Error(`unknown edition ${edition}`);
  let out = art;
  for (const [from, to] of p.swaps) {
    if (!out.includes(from)) throw new Error(`logo.svg changed: cannot find ${from} for the ${edition} palette`);
    out = out.replace(from, to);
  }
  return out;
}

/** Everything drawn on the ground for an edition: the store drawing as is; the open drawing a little smaller, plus its badge. */
export function artFor(edition, art) {
  const out = paletteArt(edition, art);
  return edition === 'open' ? `<g transform="${scaleTransform()}">${out}</g>${openBadge()}` : out;
}
export const groundColour = (edition) => PALETTES[edition].ground;

// Where the artwork sits. The enclosing circle of the artwork (measured on the rendered pixels) is centred at
// (261, 255) of 512 with a radius of about 216 (the bookmark tip is the farthest point).
export const ART_CENTRE = { x: 261, y: 255 };
export const ART_RADIUS = 216;
export const ADAPTIVE_SAFE_RADIUS_DP = 33; // 66 dp circle of the 108 dp adaptive icon
export const ADAPTIVE_SCALE = 0.153; // dp per source unit: 216 * 0.153 = 33.05 dp, the whole drawing inside the safe circle
export const ADAPTIVE_VIEWPORT = 108;

/** A full-size SVG of one variant. `ground`: rounded | square | circle | none. `scale`: of the artwork about its centre. */
export function composeSvg({ edition, ground, scale = 1, size = 512 }) {
  const { art } = splitSource(readSource());
  const body = artFor(edition, art);
  const g = groundColour(edition);
  const shape = {
    rounded: `<rect width="512" height="512" rx="116" fill="${g}"/>`,
    square: `<rect width="512" height="512" fill="${g}"/>`,
    circle: `<circle cx="256" cy="256" r="256" fill="${g}"/>`,
    none: '',
  }[ground];
  if (shape === undefined) throw new Error(`unknown ground ${ground}`);
  const tx = 256 - ART_CENTRE.x * scale;
  const ty = 256 - ART_CENTRE.y * scale;
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 512 512">` +
    `${shape}<g transform="translate(${tx} ${ty}) scale(${scale})">${body}</g></svg>`
  );
}

// ---- Android vector drawables ---------------------------------------------------------------------------------

const num = (x) => String(Math.round(x * 1000) / 1000);

function attrsOf(s) {
  const out = {};
  for (const m of s.matchAll(/([\w-]+)="([^"]*)"/g)) out[m[1]] = m[2];
  return out;
}

function shapePath(tag, a) {
  const f = (k, d = 0) => (a[k] === undefined ? d : Number(a[k]));
  if (tag === 'path') return a.d;
  if (tag === 'rect') {
    const [x, y, w, h] = [f('x'), f('y'), f('width'), f('height')];
    const rx = f('rx', f('ry', 0));
    if (!rx) return `M${num(x)},${num(y)}H${num(x + w)}V${num(y + h)}H${num(x)}Z`;
    const r = num(rx);
    return (
      `M${num(x + rx)},${num(y)}H${num(x + w - rx)}A${r},${r} 0 0 1 ${num(x + w)},${num(y + rx)}` +
      `V${num(y + h - rx)}A${r},${r} 0 0 1 ${num(x + w - rx)},${num(y + h)}` +
      `H${num(x + rx)}A${r},${r} 0 0 1 ${num(x)},${num(y + h - rx)}` +
      `V${num(y + rx)}A${r},${r} 0 0 1 ${num(x + rx)},${num(y)}Z`
    );
  }
  if (tag === 'circle' || tag === 'ellipse') {
    const [cx, cy] = [f('cx'), f('cy')];
    const [rx, ry] = tag === 'circle' ? [f('r'), f('r')] : [f('rx'), f('ry')];
    return (
      `M${num(cx - rx)},${num(cy)}A${num(rx)},${num(ry)} 0 1 0 ${num(cx + rx)},${num(cy)}` +
      `A${num(rx)},${num(ry)} 0 1 0 ${num(cx - rx)},${num(cy)}Z`
    );
  }
  throw new Error(`logo.svg: unsupported element <${tag}>`);
}

function argb(hex, alpha = 1) {
  const h = hex.replace('#', '').toUpperCase();
  const a = Math.round(alpha * 255).toString(16).padStart(2, '0').toUpperCase();
  return `#${a}${h}`;
}

/** Turns artwork markup (rect, path, circle, ellipse, g with fill/opacity) into <path> lines of a vector drawable. */
export function artToVectorPaths(art) {
  const lines = [];
  const stack = [{}];
  for (const m of art.matchAll(/<(\/?)([a-zA-Z]+)([^>]*?)(\/?)>/g)) {
    const [, closing, tag, rest, selfClose] = m;
    if (tag === 'g') {
      if (closing) stack.pop();
      else stack.push({ ...stack.at(-1), ...attrsOf(rest) });
      continue;
    }
    const inherited = stack.at(-1);
    const a = { ...attrsOf(rest) };
    const style = { fill: inherited.fill, opacity: inherited.opacity, ...a };
    const opacity = style.opacity === undefined ? 1 : Number(style.opacity);
    const out = [`<path`];
    const fill = style.fill;
    if (style.stroke) {
      out.push(`android:strokeColor="${argb(style.stroke)}"`, `android:strokeWidth="${style['stroke-width']}"`);
      if (style['stroke-linecap']) out.push(`android:strokeLineCap="${style['stroke-linecap']}"`);
      if (opacity !== 1) out.push(`android:strokeAlpha="${opacity}"`);
    }
    if (fill && fill !== 'none') {
      out.push(`android:fillColor="${argb(fill)}"`);
      if (opacity !== 1) out.push(`android:fillAlpha="${opacity}"`);
    }
    if (style['fill-rule'] === 'evenodd') out.push('android:fillType="evenOdd"');
    out.push(`android:pathData="${shapePath(tag, a)}"`);
    lines.push(out.join('\n        ') + ' />');
    void selfClose;
  }
  return lines;
}

function vectorDrawable({ intro, art, scale, centre, inner }) {
  const dp = ADAPTIVE_VIEWPORT;
  const tx = dp / 2 - centre.x * scale;
  const ty = dp / 2 - centre.y * scale;
  const indent = (lines, pad) => lines.map((p) => pad + p.replace(/\n {8}/g, `\n${pad}    `));
  // `inner` (open edition): the drawing sits in a smaller group about its centre, the badge outside it.
  const paths = inner
    ? [
        `        <group`,
        `            android:pivotX="${centre.x}"`,
        `            android:pivotY="${centre.y}"`,
        `            android:scaleX="${inner.scale}"`,
        `            android:scaleY="${inner.scale}">`,
        ...indent(artToVectorPaths(inner.art), '            '),
        `        </group>`,
        ...indent(artToVectorPaths(art), '        '),
      ]
    : indent(artToVectorPaths(art), '        ');
  return `<?xml version="1.0" encoding="utf-8"?>
<!-- ${intro}
     Generated by tools/brand/generate.mjs from docs/brand/logo.svg: edit the drawing, not this file. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="${dp}dp"
    android:height="${dp}dp"
    android:viewportWidth="${dp}"
    android:viewportHeight="${dp}">
    <group
        android:translateX="${num(tx)}"
        android:translateY="${num(ty)}"
        android:scaleX="${scale}"
        android:scaleY="${scale}">
${paths.join('\n')}
    </group>
</vector>
`;
}

// One colour silhouette for the themed (monochrome) layer: headband, ear cups, book with the face cut out, bookmark.
// Android tints the alpha of this layer. The smile is a crescent because a stroke cannot be a hole.
export const MONOCHROME_ART =
  '<path d="M112 258 C112 140 176 76 261 76 C346 76 410 140 410 258" fill="none" stroke="#000000" stroke-width="26" stroke-linecap="round"/>' +
  '<rect x="80" y="206" width="62" height="112" rx="31" fill="#000000"/><rect x="380" y="206" width="62" height="112" rx="31" fill="#000000"/>' +
  '<path fill-rule="evenodd" fill="#000000" d="M170,112H352A34,34 0 0 1 386,146V382A34,34 0 0 1 352,416H170A34,34 0 0 1 136,382V146A34,34 0 0 1 170,112Z' +
  'M199,234A17,17 0 1 0 233,234A17,17 0 1 0 199,234Z M289,234A17,17 0 1 0 323,234A17,17 0 1 0 289,234Z ' +
  'M235.95,267.05 Q261,292.95 286.05,267.05 A7,7 0 0 1 295.95,276.95 Q261,311.05 226.05,276.95 A7,7 0 0 1 235.95,267.05Z"/>' +
  '<path d="M318,410V446L340,428L362,446V410Z" fill="#000000"/>';

export function foregroundVector(edition) {
  const { art } = splitSource(readSource());
  if (edition === 'open') {
    return vectorDrawable({
      intro: `Adaptive icon foreground, ${edition} edition: the book with headphones, a little smaller, with the badge (a disc with a plus) at the lower left; all inside the 66 dp safe circle.`,
      art: openBadge(),
      inner: { scale: OPEN_ART_SCALE, art: paletteArt('open', art) },
      scale: ADAPTIVE_SCALE,
      centre: ART_CENTRE,
    });
  }
  return vectorDrawable({
    intro: `Adaptive icon foreground, ${edition} edition: the book with headphones, kept inside the 66 dp safe circle.`,
    art: artFor(edition, art),
    scale: ADAPTIVE_SCALE,
    centre: ART_CENTRE,
  });
}

// The open edition's themed layer: the same silhouette a little smaller, with a round gap cut round the badge (a clip
// path: a big square wound one way, the gap circle the other way) and the badge as a solid disc with a plus cut out.
const circlePath = (cx, cy, r, ccw = false) =>
  `M${cx - r},${cy}A${r},${r} 0 1 ${ccw ? 0 : 1} ${cx + r},${cy}A${r},${r} 0 1 ${ccw ? 0 : 1} ${cx - r},${cy}Z`;
export const MONO_GAP = `M-100,-100H700V700H-100Z${circlePath(BADGE.x, BADGE.y, BADGE.r + BADGE.ring, true)}`;
export const OPEN_MONOCHROME_BADGE = `<path fill-rule="evenodd" fill="#000000" d="${circlePath(BADGE.x, BADGE.y, BADGE.r)}${plusPath(BADGE)}"/>`;

export function monochromeVector(edition = 'store') {
  if (edition === 'open') {
    const dp = ADAPTIVE_VIEWPORT;
    const tx = num(dp / 2 - ART_CENTRE.x * ADAPTIVE_SCALE);
    const ty = num(dp / 2 - ART_CENTRE.y * ADAPTIVE_SCALE);
    const lines = (art, pad) => artToVectorPaths(art).map((p) => pad + p.replace(/\n {8}/g, `\n${pad}    `));
    return `<?xml version="1.0" encoding="utf-8"?>
<!-- Adaptive icon monochrome layer (themed icons), open edition: one-colour silhouette a little smaller, a gap cut round the badge, and the badge (a disc with a plus cut out).
     Generated by tools/brand/generate.mjs from docs/brand/logo.svg: edit the drawing, not this file. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="${dp}dp"
    android:height="${dp}dp"
    android:viewportWidth="${dp}"
    android:viewportHeight="${dp}">
    <group
        android:translateX="${tx}"
        android:translateY="${ty}"
        android:scaleX="${ADAPTIVE_SCALE}"
        android:scaleY="${ADAPTIVE_SCALE}">
        <group>
            <clip-path android:pathData="${MONO_GAP}" />
            <group
                android:pivotX="${ART_CENTRE.x}"
                android:pivotY="${ART_CENTRE.y}"
                android:scaleX="${OPEN_ART_SCALE}"
                android:scaleY="${OPEN_ART_SCALE}">
${lines(MONOCHROME_ART, '                ').join('\n')}
            </group>
        </group>
${lines(OPEN_MONOCHROME_BADGE, '        ').join('\n')}
    </group>
</vector>
`;
  }
  return vectorDrawable({
    intro: 'Adaptive icon monochrome layer (themed icons): one-colour silhouette, face cut out.',
    art: MONOCHROME_ART,
    scale: ADAPTIVE_SCALE,
    centre: ART_CENTRE,
  });
}

export const backgroundColourXml = (edition) => `<?xml version="1.0" encoding="utf-8"?>
<!-- Adaptive icon background, ${edition} edition. Generated by tools/brand/generate.mjs. -->
<resources>
    <color name="ic_launcher_background">${groundColour(edition)}</color>
</resources>
`;

export const ADAPTIVE_XML = `<?xml version="1.0" encoding="utf-8"?>
<!-- Adaptive launcher icon (minSdk 26). Generated by tools/brand/generate.mjs. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
`;

export const IOS_ICON_DIRS = { store: 'AppIcon', open: 'AppIconOpen' };
export const IOS_CONTENTS_JSON =
  JSON.stringify(
    {
      images: [{ filename: 'Icon-App-1024x1024@1x.png', idiom: 'universal', platform: 'ios', size: '1024x1024' }],
      info: { author: 'xcode', version: 1 },
    },
    null,
    2,
  ) + '\n';

export const ALTSTORE_ICON = 'tools/release/altstore/icon.png';
export const LEGACY_DENSITIES = { mdpi: 48, hdpi: 72, xhdpi: 96, xxhdpi: 144, xxxhdpi: 192 };

/** Every generated file: { path (from the repo root), kind: 'text' | 'png', text | svg + size }. */
export function outputs() {
  const res = (edition) =>
    edition === 'store' ? 'app/android/app/src/main/res' : `app/android/app/src/${edition}/res`;
  const files = [];
  for (const edition of EDITIONS) {
    const r = res(edition);
    files.push({ path: `${r}/drawable/ic_launcher_foreground.xml`, kind: 'text', text: foregroundVector(edition) });
    files.push({ path: `${r}/values/ic_launcher_background.xml`, kind: 'text', text: backgroundColourXml(edition) });
    for (const [density, px] of Object.entries(LEGACY_DENSITIES)) {
      files.push({ path: `${r}/mipmap-${density}/ic_launcher.png`, kind: 'png', size: px, svg: composeSvg({ edition, ground: 'rounded', size: px }), alpha: true });
      files.push({ path: `${r}/mipmap-${density}/ic_launcher_round.png`, kind: 'png', size: px, svg: composeSvg({ edition, ground: 'circle', size: px }), alpha: true });
    }
  }
  const main = res('store');
  files.push({ path: `${main}/drawable/ic_launcher_monochrome.xml`, kind: 'text', text: monochromeVector() });
  files.push({ path: `${res('open')}/drawable/ic_launcher_monochrome.xml`, kind: 'text', text: monochromeVector('open') });
  files.push({ path: `${main}/mipmap-anydpi-v26/ic_launcher.xml`, kind: 'text', text: ADAPTIVE_XML });
  files.push({ path: `${main}/mipmap-anydpi-v26/ic_launcher_round.xml`, kind: 'text', text: ADAPTIVE_XML });
  for (const edition of EDITIONS) {
    const ios = `app/ios/Runner/Assets.xcassets/${IOS_ICON_DIRS[edition]}.appiconset`;
    files.push({ path: `${ios}/Icon-App-1024x1024@1x.png`, kind: 'png', size: 1024, svg: composeSvg({ edition, ground: 'square', size: 1024 }), alpha: false });
    files.push({ path: `${ios}/Contents.json`, kind: 'text', text: IOS_CONTENTS_JSON });
  }
  // The icon of the AltStore source (OPN-306): the open edition's iOS picture, square and opaque like the app's own, at 512 px.
  files.push({ path: ALTSTORE_ICON, kind: 'png', size: 512, svg: composeSvg({ edition: 'open', ground: 'square', size: 512 }), alpha: false });
  return files;
}

// The contact sheet of the icon variants (a check for people, not shipped): adaptive layers in the three mask shapes
// launchers use (circle, squircle, rounded square) at 48, 96 and 192 px, on light and dark pages, for both editions
// and themed, the iOS icon, and the safe-zone check (the 66 dp circle must hold the whole drawing).
import { ADAPTIVE_SAFE_RADIUS_DP, ADAPTIVE_SCALE, ADAPTIVE_VIEWPORT, ART_CENTRE, MONOCHROME_ART, MONO_GAP, OPEN_ART_SCALE, OPEN_MONOCHROME_BADGE, artFor, composeSvg, groundColour, readSource, splitSource } from './lib.mjs';

const SIZES = [48, 96, 192, 288];
const MASKS = {
  circle: `<circle cx="54" cy="54" r="36"/>`,
  squircle: (() => {
    const pts = [];
    for (let i = 0; i < 96; i++) {
      const t = (i / 96) * 2 * Math.PI;
      const c = Math.cos(t);
      const s = Math.sin(t);
      pts.push(`${(54 + 36 * Math.sign(c) * Math.abs(c) ** 0.5).toFixed(2)},${(54 + 36 * Math.sign(s) * Math.abs(s) ** 0.5).toFixed(2)}`);
    }
    return `<polygon points="${pts.join(' ')}"/>`;
  })(),
  'rounded square': `<rect x="18" y="18" width="72" height="72" rx="15"/>`,
};

let uid = 0;
const layerGroup = (art) => {
  const tx = ADAPTIVE_VIEWPORT / 2 - ART_CENTRE.x * ADAPTIVE_SCALE;
  const ty = ADAPTIVE_VIEWPORT / 2 - ART_CENTRE.y * ADAPTIVE_SCALE;
  return `<g transform="translate(${tx} ${ty}) scale(${ADAPTIVE_SCALE})">${art}</g>`;
};

function cell({ mask, size, background, art, extra = '' }) {
  const id = `m${uid++}`;
  return (
    `<svg width="${size}" height="${size}" viewBox="18 18 72 72"><defs><clipPath id="${id}">${MASKS[mask]}</clipPath></defs>` +
    `<g clip-path="url(#${id})"><rect width="108" height="108" fill="${background}"/>${layerGroup(art)}</g>${extra}</svg>`
  );
}

const tint = (art, colour) => art.replaceAll('#000000', colour);
// The open themed layer as the vector drawable has it: silhouette smaller and clipped round the badge, then the badge.
let clipId = 0;
const openMono = () => {
  const id = `c${clipId++}`;
  const k = OPEN_ART_SCALE;
  return (
    `<clipPath id="${id}"><path d="${MONO_GAP}"/></clipPath><g clip-path="url(#${id})"><g transform="translate(${ART_CENTRE.x * (1 - k)} ${ART_CENTRE.y * (1 - k)}) scale(${k})">${MONOCHROME_ART}</g></g>` +
    OPEN_MONOCHROME_BADGE
  );
};

export function previewHtml() {
  const { art } = splitSource(readSource());
  const panels = [
    { name: 'light page', page: '#F4F3EE', text: '#1B2233', themed: { bg: '#CDE5DF', fg: '#0A3A32' } },
    { name: 'dark page', page: '#141816', text: '#E8EDEA', themed: { bg: '#2E3F3B', fg: '#B6E3D8' } },
  ];
  const rows = (panel) => {
    const variants = [
      ['store (Golpo)', (m, s) => cell({ mask: m, size: s, background: groundColour('store'), art: artFor('store', art) })],
      ['open (Golpo Open)', (m, s) => cell({ mask: m, size: s, background: groundColour('open'), art: artFor('open', art) })],
      ['themed icon (store)', (m, s) => cell({ mask: m, size: s, background: panel.themed.bg, art: tint(MONOCHROME_ART, panel.themed.fg) })],
      ['themed icon (open)', (m, s) => cell({ mask: m, size: s, background: panel.themed.bg, art: tint(openMono(), panel.themed.fg) })],
    ];
    return variants
      .map(([label, make]) => {
        const groups = Object.keys(MASKS)
          .map((m) => `<div class="g">${SIZES.map((s) => make(m, s)).join('')}<span>${m}</span></div>`)
          .join('');
        return `<div class="row"><b>${label}</b><div class="gs">${groups}</div></div>`;
      })
      .join('');
  };
  const ios = (edition) =>
    `<span class="ios">` + [29, 40, 60, 120, 180].map((s) => `<span style="display:inline-block;width:${s}px;height:${s}px;border-radius:22.4%;overflow:hidden">${composeSvg({ edition, ground: 'square', size: s })}</span>`).join('') + `</span>`;
  // Safe-zone check: the whole 108 dp layer, the 66 dp safe circle (red) and the 72 dp visible area (blue).
  const r = ADAPTIVE_SAFE_RADIUS_DP;
  const safe = (edition) =>
    `<svg width="324" height="324" viewBox="0 0 108 108"><rect width="108" height="108" fill="${groundColour(edition)}"/>${layerGroup(artFor(edition, art))}` +
    `<circle cx="54" cy="54" r="${r}" fill="none" stroke="#E5322D" stroke-width=".4" stroke-dasharray="1.2 .8"/><rect x="18" y="18" width="72" height="72" fill="none" stroke="#2D6BE5" stroke-width=".3"/></svg>`;
  const html = `<!doctype html><html><head><meta charset="utf-8"><style>
body{margin:0;font:14px/1.3 -apple-system,system-ui,sans-serif;background:#fff;display:flex;flex-direction:column}
.panel{padding:20px 28px}.panel h2{margin:0 0 12px;font-size:16px}
.row{display:flex;align-items:flex-end;gap:16px;margin-bottom:14px}.row>b{width:130px;font-weight:600;padding-bottom:6px}
.gs{display:flex;gap:34px}.g{display:flex;align-items:flex-end;gap:10px;position:relative}
.g span{position:absolute;bottom:-17px;left:0;font-size:11px;opacity:.7}
.extra{display:flex;flex-wrap:wrap;gap:40px;align-items:flex-end;padding:20px 28px;background:#fff;color:#1B2233}
.ios{display:flex;gap:12px;align-items:flex-end}
.extra>div{display:flex;flex-direction:column;gap:6px;font-size:12px}
</style></head><body>
${panels.map((p) => `<div class="panel" style="background:${p.page};color:${p.text}"><h2>${p.name}</h2>${rows(p)}</div>`).join('')}
<div class="extra"><div>${ios('store')}<span>iOS store, as on a home screen and in Settings</span></div><div>${ios('open')}<span>iOS open</span></div>
<div>${safe('store')}<span>store: red = 66 dp safe circle, blue = 72 dp visible area</span></div>
<div>${safe('open')}<span>open</span></div></div>
</body></html>`;
  return { html, width: 2300, height: 3300 };
}

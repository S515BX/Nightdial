// Renders the Apple TV icon's layers (they slide against each other when the icon is selected) and the Top Shelf pictures
// into tvos/NightdialTV/Icons.xcassets. Run: NODE_PATH=$(npm root -g) node brand/render-tv.js
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const DIR = __dirname, OUT = path.join(DIR, '..', 'tvos', 'NightdialTV', 'Icons.xcassets', 'App Icon & Top Shelf Image.brandassets');
const svg = fs.readFileSync(path.join(DIR, 'icon.svg'), 'utf8');
const inner = svg.replace(/^[\s\S]*?<svg[^>]*>/, '').replace(/<\/svg>\s*$/, '');
const defs = inner.match(/<defs>[\s\S]*?<\/defs>/)[0];
const part = (from, to) => inner.slice(inner.indexOf(from), to ? inner.indexOf(to) : undefined);
const middle = part('<!-- dial ticks -->', '<!-- play button in the sky -->'), front = part('<!-- play button in the sky -->');
const font = 'data:font/ttf;base64,' + fs.readFileSync(path.join(DIR, '..', 'fonts', 'subset', 'Poppins-SemiBold.ttf')).toString('base64');
const sky = 'background:radial-gradient(circle at 0 0,rgba(76,201,240,.5),transparent 58%),radial-gradient(circle at 100% 112%,rgba(255,107,139,.46),transparent 58%),linear-gradient(135deg,#20253a,#151925 55%,#0d0f17)';
// the artwork, centered on the dial, as tall as the icon
const art = (body, w, h, k) => { const s = h * k / 1024; return `<svg style="position:absolute;inset:0" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${defs}<g transform="translate(${w / 2 - 520 * s} ${h / 2 - 512 * s}) scale(${s})">${body}</g></svg>`; };
const page = (w, h, body, back) => `<!doctype html><html><head><style>@font-face{font-family:P;src:url(${font})}html,body{margin:0;background:transparent}
.b{position:relative;width:${w}px;height:${h}px;overflow:hidden;${back ? sky : ''}}</style></head><body><div class="b">${body}</div></body></html>`;
const shelf = (w, h) => page(w, h, `<div style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;gap:${h * .07}px;font-family:P">
<div style="position:relative;width:${h * .46}px;height:${h * .46}px;border-radius:${h * .1}px;overflow:hidden;box-shadow:0 ${h * .03}px ${h * .1}px rgba(0,0,0,.45)">${svg.replace('width="1024" height="1024"', 'width="100%" height="100%"')}</div>
<div style="font-size:${h * .17}px;color:#fff;letter-spacing:-.01em;line-height:1">Nightdial<div style="margin-top:${h * .035}px;font-size:${h * .05}px;letter-spacing:.18em;color:#9fe9d6">LIVE TV GUIDE</div></div></div>`, true);
(async () => {
  const b = await chromium.launch(), p = await b.newPage();
  async function shot(html, w, h, file, clear) {
    await p.setViewportSize({ width: w, height: h });
    await p.setContent(html, { waitUntil: 'load' });
    await p.evaluate(() => document.fonts.ready);
    const to = path.join(OUT, file); fs.mkdirSync(path.dirname(to), { recursive: true });
    await p.screenshot({ path: to, omitBackground: !!clear, clip: { x: 0, y: 0, width: w, height: h } });
  }
  for (const [stack, w, h, scales] of [['App Icon', 400, 240, [1, 2]], ['App Icon - App Store', 1280, 768, [1]]])
    for (const s of scales) {
      const at = l => `${stack}.imagestack/${l}.imagestacklayer/Content.imageset/${l.toLowerCase()}@${s}x.png`, W = w * s, H = h * s;
      await shot(page(W, H, '', true), W, H, at('Back'));
      await shot(page(W, H, art(middle, W, H, .98)), W, H, at('Middle'), true);
      await shot(page(W, H, art(front, W, H, .98)), W, H, at('Front'), true);
    }
  for (const s of [1, 2]) {
    await shot(shelf(1920 * s, 720 * s), 1920 * s, 720 * s, `Top Shelf Image.imageset/shelf@${s}x.png`);
    await shot(shelf(2320 * s, 720 * s), 2320 * s, 720 * s, `Top Shelf Image Wide.imageset/shelf-wide@${s}x.png`);
  }
  await b.close();
})();

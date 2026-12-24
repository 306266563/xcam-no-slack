// 验证生产页 webroot/index.html 合入 v6 后的布局与错误。
const puppeteer = require('puppeteer-core'), path = require('path');
(async () => {
  const b = await puppeteer.launch({ executablePath: 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', headless: 'new', args: ['--no-sandbox', '--disable-gpu', '--allow-file-access-from-files'] });
  const out = [];
  for (const width of [564, 375, 360, 320]) {
    const p = await b.newPage();
    await p.setViewport({ width, height: 820, deviceScaleFactor: 1 });
    const errors = [];
    p.on('console', m => { if (m.type() === 'error') errors.push(m.text()); });
    p.on('pageerror', e => errors.push('PAGEERROR: ' + e.message));
    await p.goto('file:///' + path.resolve(__dirname, '../../webroot/index.html').replace(/\\/g, '/'), { waitUntil: 'load' });
    await p.evaluate(() => document.fonts.ready);
    await new Promise(r => setTimeout(r, 700));
    const res = await p.evaluate(() => {
      const q = s => document.querySelector(s);
      const rect = n => { const r = n.getBoundingClientRect(); return [+r.x.toFixed(1), +r.y.toFixed(1), +r.width.toFixed(1), +r.height.toFixed(1)]; };
      const art = q('.hero-art'), badge = q('.hyper-flower'), hero = q('.card.hero');
      const svgShapes = art ? { paths: art.querySelectorAll('path').length, circles: art.querySelectorAll('circle').length, rects: art.querySelectorAll('rect').length, gradients: art.querySelectorAll('radialGradient,linearGradient').length } : null;
      const badgeShapes = badge ? { rects: badge.querySelectorAll('rect').length, circles: badge.querySelectorAll('circle').length } : null;
      return {
        badgeTag: badge ? badge.tagName : null, badgeClass: badge ? badge.getAttribute('class') : null, badge: badge ? rect(badge) : null, badgeShapes,
        oldLens: !!q('.hero-lens'), oldFlowerI: !!q('.hyper-flower i'),
        artTag: art ? art.tagName : null, artClass: art ? art.getAttribute('class') : null, art: art ? rect(art) : null, svgShapes,
        artOverflow: art ? getComputedStyle(art).overflow : null,
        hero: rect(hero), heroCopy: rect(q('.hero-copy')), title: rect(q('#heroTitle')), sub: rect(q('#heroSub')), pageTitle: rect(q('#pageTitle')), kicker: rect(q('.top-kicker')),
        heroTitle: q('#heroTitle').textContent.trim(), kickerText: q('.top-kicker').textContent.replace(/\s+/g, ' ').trim(),
        tabs: document.querySelectorAll('.page').length,
      };
    });
    const h = res.hero, a = res.art;
    const inside = a && a[0] >= h[0] && a[1] >= h[1] && a[0] + a[2] <= h[0] + h[2] + .2 && a[1] + a[3] <= h[1] + h[3] + .2;
    const overlapCopy = a && res.heroCopy && !(a[0] + a[2] <= res.heroCopy[0] || res.heroCopy[0] + res.heroCopy[2] <= a[0]);
    out.push({ width, ...res, artInsideHero: inside, artOverlapsHeroCopyBox: overlapCopy, errors });
    await p.close();
  }
  console.log(JSON.stringify(out, null, 1));
  await b.close();
})();
